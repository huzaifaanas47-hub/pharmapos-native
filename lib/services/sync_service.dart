import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import 'license.dart';

class SyncResult {
  final int syncedSales;
  final int syncedMeds;
  final int syncedCustomers;
  final int syncedReceiving;
  final int syncedTemps;
  final int syncedMutations;
  final int errors;
  final bool catalogUpdated;
  final bool sessionExpired;
  final String message;

  const SyncResult({
    this.syncedSales = 0,
    this.syncedMeds = 0,
    this.syncedCustomers = 0,
    this.syncedReceiving = 0,
    this.syncedTemps = 0,
    this.syncedMutations = 0,
    this.errors = 0,
    this.catalogUpdated = false,
    this.sessionExpired = false,
    required this.message,
  });
}

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _pollTimer;
  bool isSyncing = false;
  bool _checkingVersion = false;
  bool isOnline = true;
  bool sessionExpired = false;
  bool autoSync = true;
  bool _supportsSyncVersion = true;
  int _ticks = 0;
  String _lastServerVersion = '';
  String? lastSyncAt;
  DateTime? lastSyncTime;
  String? lastSyncMessage;
  String? lastSyncError;
  String serverUrl = '';
  String username = '';
  String fullName = '';
  String role = 'ADMIN';
  String storeName = 'PharmaPOS';
  String plan = '';
  String planStatus = '';
  String trialEndsAt = '';
  String referralCode = '';
  bool offlineDemo = false;
  String? lockReason;
  DateTime? _lastSeen;
  bool serverOutdated = false;
  String _cookie = '';
  String _csrf = '';

  /// Incremented every time fresh data is pulled from the web DB (or pushed).
  /// Every screen listens to this so changes on the web appear LIVE on PC & Android.
  final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

  final List<void Function()> _listeners = [];
  void addListener(void Function() cb) => _listeners.add(cb);
  void removeListener(void Function() cb) => _listeners.remove(cb);
  void _notify() {
    for (final cb in List.of(_listeners)) {
      cb();
    }
  }

  void _bumpDataVersion() {
    dataVersion.value++;
  }

  /// Locks or unlocks from the saved expiry date. Needs no internet.
  Future<void> checkLicense() async {
    final now = DateTime.now();
    final reason = username.isEmpty ? null : licenseLock(plan: plan, status: planStatus, endsAt: trialEndsAt, now: now, lastSeen: _lastSeen);
    if (_lastSeen == null || now.isAfter(_lastSeen!)) {
      final save = _lastSeen == null || now.difference(_lastSeen!).inSeconds >= 60;
      _lastSeen = now;
      if (save) (await SharedPreferences.getInstance()).setInt('last_seen', now.millisecondsSinceEpoch);
    }
    if (reason != lockReason) {
      lockReason = reason;
      _notify();
    }
  }

  /// The server has just answered, so its dates and this device's clock are accepted afresh.
  Future<void> _serverConfirmed() async {
    _lastSeen = null;
    await checkLicense();
    _notify();
  }

  /// "Check again" on the lock screen.
  Future<String?> recheck() async {
    if (await _refreshSession() == true) return lockReason == null ? null : 'The server still shows this subscription as ended.';
    return 'Could not check. Connect to the internet, or sign out and sign in again.';
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    serverUrl = prefs.getString('server_url') ?? '';
    username = prefs.getString('username') ?? '';
    fullName = prefs.getString('full_name') ?? '';
    role = prefs.getString('role') ?? 'ADMIN';
    storeName = prefs.getString('store_name') ?? 'PharmaPOS';
    plan = prefs.getString('plan') ?? '';
    planStatus = prefs.getString('plan_status') ?? '';
    trialEndsAt = prefs.getString('trial_ends_at') ?? '';
    referralCode = prefs.getString('referral_code') ?? '';
    // Demo mode never expired, so it is gone. An old demo session has to sign in.
    offlineDemo = false;
    final seen = prefs.getInt('last_seen');
    _lastSeen = seen == null ? null : DateTime.fromMillisecondsSinceEpoch(seen);
    autoSync = prefs.getBool('auto_sync') ?? true;
    _cookie = prefs.getString('session_cookie') ?? '';
    _csrf = prefs.getString('csrf_token') ?? '';
    _lastServerVersion = prefs.getString('last_server_version') ?? '';
    lastSyncAt = prefs.getString('last_sync_at');
    lastSyncMessage = prefs.getString('last_sync_msg');
    if (lastSyncAt != null) lastSyncTime = DateTime.tryParse(lastSyncAt!);

    await checkLicense();

    try {
      final conn = await _connectivity.checkConnectivity();
      isOnline = _hasNet(conn);
    } catch (_) {
      isOnline = true;
    }

    _sub?.cancel();
    _sub = _connectivity.onConnectivityChanged.listen((results) {
      final nowOnline = _hasNet(results);
      final cameBack = !isOnline && nowOnline;
      isOnline = nowOnline;
      _notify();
      if (cameBack && autoSync && isLoggedIn && !offlineDemo && !sessionExpired) {
        syncAll();
      }
    });

    // Fast lightweight live-change detector: checks a ~70-byte fingerprint every 6 seconds.
    // The instant anything changes on the web DB, it pulls fresh data and refreshes every screen.
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      checkLicense();
      if (!autoSync || !isLoggedIn || offlineDemo || sessionExpired || isSyncing) return;
      _ticks++;
      _smartCheckForChanges();
    });
  }

  Future<void> _smartCheckForChanges() async {
    if (_checkingVersion || isSyncing) return;
    _checkingVersion = true;
    try {
      // Push immediately if any local items are waiting.
      final pending = await LocalDb.instance.pendingCount();
      if (pending > 0) {
        await syncAll();
        return;
      }

      if (_supportsSyncVersion) {
        final res = await http
            .get(Uri.parse('$serverUrl/api/sync-version'), headers: _headers())
            .timeout(const Duration(seconds: 8));
        _captureCookie(res);
        if (res.statusCode == 404) {
          // Older web backend without /api/sync-version: fall back to polling every 24s.
          _supportsSyncVersion = false;
          await syncAll();
          return;
        }
        if (res.statusCode == 401) {
          sessionExpired = true;
          _notify();
          return;
        }
        if (res.statusCode == 200) {
          final data = _safeJson(res.body);
          if (data != null && data['ok'] == true) {
            isOnline = true;
            sessionExpired = false;
            final remoteVer = (data['version'] ?? '').toString();
            if (remoteVer.isNotEmpty && remoteVer != _lastServerVersion) {
              _lastServerVersion = remoteVer;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('last_server_version', remoteVer);
              await syncAll(forcePull: true);
            } else {
              _notify();
            }
          }
        }
      } else if (_ticks % 4 == 0) {
        // Fallback when server lacks /api/sync-version: sync every 24 seconds.
        await syncAll();
      }
    } catch (_) {
      // Transient blip — keep UI calm and retry on next tick.
    } finally {
      _checkingVersion = false;
    }
  }

  Future<void> setAutoSync(bool value) async {
    autoSync = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_sync', value);
    _notify();
  }

  bool get isLoggedIn => offlineDemo || (_cookie.isNotEmpty && serverUrl.isNotEmpty);

  void updateLocalStoreName(String name) {
    if (name.trim().isNotEmpty) {
      storeName = name.trim();
      _notify();
    }
  }

  String get syncStatusLabel {
    if (sessionExpired) return 'Sign in';
    if (isSyncing) return 'Syncing…';
    if (offlineDemo) return 'Demo';
    if (!isOnline) return 'Offline';
    if (lastSyncTime == null) return 'Online';
    final diff = DateTime.now().difference(lastSyncTime!).inSeconds;
    if (diff < 12) return 'Live';
    if (diff < 60) return 'Live • ${diff}s';
    final mins = diff ~/ 60;
    if (mins < 60) return 'Synced ${mins}m';
    return 'Online';
  }

  String get planBadgeText {
    if (offlineDemo) return 'Offline Demo';
    if (plan.isEmpty) return '';
    if (plan.toUpperCase() == 'LIFETIME') return '∞ Lifetime';
    if (trialEndsAt.isNotEmpty) {
      final dt = DateTime.tryParse(trialEndsAt.replaceFirst(' ', 'T'));
      if (dt != null) {
        final days = dt.difference(DateTime.now()).inDays + 1;
        if (days <= 0) return 'Expired';
        return planStatus == 'TRIAL' ? 'Trial • ${days}d' : '$plan • ${days}d';
      }
    }
    return plan;
  }

  static bool _hasNet(List<ConnectivityResult> r) => r.any((e) => e != ConnectivityResult.none);

  String _cleanBase(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  /// Properly extracts `pharmapos=<id>` case-insensitively even when Set-Cookie contains commas in Expires.
  void _captureCookie(http.Response res) {
    final raw = res.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final m = RegExp(r'(?:^|[,;\s])(pharmapos=[^;,\s]+)', caseSensitive: false).firstMatch(raw);
    if (m != null) _cookie = m.group(1)!;
  }

  Map<String, String> _headers({bool json = false}) => {
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (_cookie.isNotEmpty) 'Cookie': _cookie,
        if (_csrf.isNotEmpty) 'X-CSRF-Token': _csrf,
      };

  Map<String, dynamic>? _safeJson(String body) {
    try {
      final d = jsonDecode(body);
      return d is Map<String, dynamic> ? d : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isValidationError(int code) => code == 400 || code == 403 || code == 404 || code == 409 || code == 422;

  /// Persists any App->Web change in SQLite `sync_mutations` and immediately syncs when online.
  /// Ensures changes NEVER get silently dropped offline or overwritten by a stale server pull.
  Future<void> queueMutation({
    required String endpoint,
    required String kind,
    required String summary,
    required Map<String, dynamic> payload,
    Map<String, dynamic>? meta,
    bool syncNow = true,
  }) async {
    await LocalDb.instance.queueMutation(
      clientUuid: const Uuid().v4(),
      endpoint: endpoint,
      kind: kind,
      summary: summary,
      payload: payload,
      meta: meta,
    );
    _notify();
    if (syncNow && autoSync && !offlineDemo && isLoggedIn && !sessionExpired) {
      await syncAll();
    }
  }

  Future<String?> login({required String baseUrl, required String user, required String password}) async {
    var base = _cleanBase(baseUrl);
    if (base.isEmpty || (!base.startsWith('http://') && !base.startsWith('https://'))) {
      return 'Enter your full server URL (e.g. https://yoursite.com/pa1/index.php).';
    }
    try {
      _cookie = '';
      var getRes = await http.get(Uri.parse('$base/login')).timeout(const Duration(seconds: 12));
      if (getRes.statusCode == 404 && !base.endsWith('/index.php')) {
        final withIndex = '$base/index.php';
        final retryRes = await http.get(Uri.parse('$withIndex/login')).timeout(const Duration(seconds: 12));
        if (retryRes.statusCode == 200) {
          base = withIndex;
          getRes = retryRes;
        }
      }
      if (getRes.statusCode != 200) return 'Cannot reach login page (HTTP ${getRes.statusCode}). Check Server URL.';
      _captureCookie(getRes);
      final csrfMatch = RegExp(r'name="_csrf"\s+value="([^"]+)"').firstMatch(getRes.body);
      final formCsrf = csrfMatch?.group(1) ?? '';

      final client = http.Client();
      final req = http.Request('POST', Uri.parse('$base/login'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/x-www-form-urlencoded'
        ..headers['Cookie'] = _cookie
        ..bodyFields = {'_csrf': formCsrf, 'username': user.trim(), 'password': password};
      final streamed = await client.send(req).timeout(const Duration(seconds: 12));
      final postRes = await http.Response.fromStream(streamed);
      client.close();
      _captureCookie(postRes);

      if (postRes.statusCode != 302 && postRes.statusCode != 303 && postRes.statusCode != 200) {
        return 'Login failed (HTTP ${postRes.statusCode}).';
      }

      final sessRes = await http.get(Uri.parse('$base/api/session'), headers: _headers()).timeout(const Duration(seconds: 12));
      if (sessRes.statusCode == 403) {
        final b = _safeJson(sessRes.body);
        return (b?['error'] ?? 'Subscription expired or suspended.').toString();
      }
      if (sessRes.statusCode != 200) return 'Invalid username or password.';
      final sess = _safeJson(sessRes.body);
      if (sess == null || sess['ok'] != true) return (sess?['error'] ?? 'Invalid username or password.').toString();

      _csrf = (sess['csrf'] ?? '').toString();
      serverUrl = base;
      username = (sess['username'] ?? user).toString();
      fullName = (sess['full_name'] ?? username).toString();
      role = (sess['role'] ?? 'ADMIN').toString();
      final sn = (sess['store_name'] ?? '').toString().trim();
      storeName = sn.isNotEmpty ? sn : 'PharmaPOS';
      plan = (sess['plan'] ?? '').toString();
      planStatus = (sess['status'] ?? '').toString();
      trialEndsAt = (sess['trial_ends_at'] ?? '').toString();
      referralCode = (sess['referral_code'] ?? '').toString();
      offlineDemo = false;
      sessionExpired = false;
      isOnline = true;
      _supportsSyncVersion = true;
      await _serverConfirmed();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('server_url', serverUrl);
      await prefs.setString('username', username);
      await prefs.setString('full_name', fullName);
      await prefs.setString('role', role);
      await prefs.setString('store_name', storeName);
      await prefs.setString('plan', plan);
      await prefs.setString('plan_status', planStatus);
      await prefs.setString('trial_ends_at', trialEndsAt);
      await prefs.setString('referral_code', referralCode);
      await prefs.setBool('offline_demo', false);
      await prefs.setString('session_cookie', _cookie);
      await prefs.setString('csrf_token', _csrf);

      await syncAll(forcePull: true);
      _notify();
      return null;
    } catch (e) {
      return 'Connection error: $e';
    }
  }

  Future<void> logout() async {
    _cookie = '';
    _csrf = '';
    _lastServerVersion = '';
    offlineDemo = false;
    sessionExpired = false;
    username = '';
    fullName = '';
    plan = '';
    planStatus = '';
    trialEndsAt = '';
    referralCode = '';
    lockReason = null;
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['username', 'plan', 'plan_status', 'trial_ends_at']) {
      await prefs.remove(k);
    }
    await prefs.remove('session_cookie');
    await prefs.remove('csrf_token');
    await prefs.remove('last_server_version');
    await prefs.setBool('offline_demo', false);
    _notify();
  }

  /// Returns `true` when session is valid, `false` when 401/403 expired, `null` when unreachable.
  Future<bool?> _refreshSession() async {
    if (serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http.get(Uri.parse('$serverUrl/api/session'), headers: _headers()).timeout(const Duration(seconds: 10));
      _captureCookie(res);
      isOnline = true;
      if (res.statusCode == 401) {
        sessionExpired = true;
        return false;
      }
      if (res.statusCode == 403) {
        final b = _safeJson(res.body);
        lastSyncMessage = (b?['error'] ?? 'Plan expired or suspended.').toString();
        sessionExpired = true;
        // Remember the website's refusal, so the app stays locked without internet too.
        final error = lastSyncMessage!.toLowerCase();
        if (error.contains('suspended') || error.contains('subscription')) {
          final prefs = await SharedPreferences.getInstance();
          if (error.contains('suspended')) {
            planStatus = 'SUSPENDED';
          } else {
            plan = 'EXPIRED';
            trialEndsAt = DateTime.now().subtract(const Duration(days: 1)).toString();
          }
          await prefs.setString('plan', plan);
          await prefs.setString('plan_status', planStatus);
          await prefs.setString('trial_ends_at', trialEndsAt);
          await checkLicense();
        }
        return false;
      }
      if (res.statusCode != 200) return null;
      final data = _safeJson(res.body);
      if (data == null || data['ok'] != true) return null;
      sessionExpired = false;
      _csrf = (data['csrf'] ?? _csrf).toString();
      if (data['role'] != null) role = data['role'].toString();
      final sn = (data['store_name'] ?? '').toString().trim();
      if (sn.isNotEmpty) storeName = sn;
      if (data['plan'] != null) plan = data['plan'].toString();
      if (data['status'] != null) planStatus = data['status'].toString();
      if (data['trial_ends_at'] != null) trialEndsAt = data['trial_ends_at'].toString();
      if (data['referral_code'] != null) referralCode = data['referral_code'].toString();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('session_cookie', _cookie);
      await prefs.setString('csrf_token', _csrf);
      await prefs.setString('store_name', storeName);
      await prefs.setString('role', role);
      await prefs.setString('plan', plan);
      await prefs.setString('plan_status', planStatus);
      await prefs.setString('trial_ends_at', trialEndsAt);
      await prefs.setString('referral_code', referralCode);
      await _serverConfirmed();
      return true;
    } catch (_) {
      isOnline = false;
      return null;
    }
  }

  /// Pulls catalog + store settings + qualified persons + customers + suppliers + bills/returns snapshot.
  Future<bool> refreshCatalog() async {
    if (offlineDemo || serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http.get(Uri.parse('$serverUrl/api/catalog'), headers: _headers()).timeout(const Duration(seconds: 20));
      if (res.statusCode == 401) {
        sessionExpired = true;
        lastSyncError = 'Session expired (HTTP 401)';
        return false;
      }
      if (res.statusCode != 200) {
        lastSyncError = 'Catalog HTTP ${res.statusCode}';
        return false;
      }
      final data = _safeJson(res.body);
      if (data == null || data['ok'] != true || data['items'] is! List) {
        lastSyncError = 'Invalid catalog response';
        return false;
      }
      lastSyncError = null;
      await LocalDb.instance.replaceMedicines(
        (data['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
      );
      if (data['store'] is Map) {
        final st = Map<String, dynamic>.from(data['store'] as Map);
        await LocalDb.instance.saveStoreSettings(st);
        final sn = (st['store_name'] ?? '').toString().trim();
        if (sn.isNotEmpty) storeName = sn;
      }
      if (data['qps'] is List) {
        await LocalDb.instance.replaceQualifiedPersons(
          (data['qps'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
        );
      }
      if (data['customers'] is List) {
        await LocalDb.instance.mergeServerCustomers(
          (data['customers'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
        );
      }
      if (data['suppliers'] is List) {
        await LocalDb.instance.replaceSuppliers(
          (data['suppliers'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
        );
      }
      isOnline = true;
      // Full snapshot (bills, returns, live Udhar balances, ledger, expenses, suppliers, register, store).
      try {
        final snap = await http.get(Uri.parse('$serverUrl/api/snapshot'), headers: _headers()).timeout(const Duration(seconds: 20));
        serverOutdated = snap.statusCode == 404;
        if (snap.statusCode == 200) {
          final all = _safeJson(snap.body);
          if (all != null && all['ok'] == true) {
            await LocalDb.instance.importServerData(all);
            final name = ((all['store'] as Map?)?['store_name'] ?? '').toString().trim();
            if (name.isNotEmpty) storeName = name;
          } else {
            lastSyncError = 'Snapshot parse failed';
          }
        } else if (snap.statusCode != 404) {
          lastSyncError = 'Snapshot HTTP ${snap.statusCode}';
        }
      } catch (e) {
        lastSyncError = 'Snapshot error: $e';
      }
      lastSyncTime = DateTime.now();
      lastSyncAt = lastSyncTime!.toIso8601String();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_sync_at', lastSyncAt!);
      // Store latest server version hash right after pulling so next 6s poll won't double-fetch.
      if (_supportsSyncVersion) {
        try {
          final vr = await http.get(Uri.parse('$serverUrl/api/sync-version'), headers: _headers()).timeout(const Duration(seconds: 6));
          if (vr.statusCode == 200) {
            final vd = _safeJson(vr.body);
            final v = (vd?['version'] ?? '').toString();
            if (v.isNotEmpty) {
              _lastServerVersion = v;
              await prefs.setString('last_server_version', v);
            }
          }
        } catch (_) {}
      }
      _bumpDataVersion();
      return true;
    } catch (e) {
      lastSyncError = 'Sync error: $e';
      return false;
    }
  }

  Future<Map<String, dynamic>> apiGet(String path, {Duration timeout = const Duration(seconds: 20)}) async {
    if (offlineDemo || serverUrl.isEmpty) {
      throw Exception('Connect to your web server to use this feature.');
    }
    final state = await _refreshSession();
    if (state == false) throw Exception('Session expired. Please sign in again.');
    if (state == null) throw Exception('Cannot reach server right now.');
    final res = await http.get(Uri.parse('$serverUrl$path'), headers: _headers()).timeout(timeout);
    _captureCookie(res);
    if (res.statusCode == 401) {
      sessionExpired = true;
      _notify();
      throw Exception('Session expired. Please sign in again.');
    }
    final data = _safeJson(res.body);
    if (res.statusCode == 200 && data != null && data['ok'] != false) {
      return data;
    }
    throw Exception((data?['error'] ?? 'Request failed (HTTP ${res.statusCode})').toString());
  }

  Future<Map<String, dynamic>> apiPost(String path, Map<String, dynamic> body, {Duration timeout = const Duration(seconds: 45)}) async {
    if (offlineDemo || serverUrl.isEmpty) {
      throw Exception('Connect to your web server to use AI & catalog features.');
    }
    final state = await _refreshSession();
    if (state == false) throw Exception('Session expired. Please sign in again.');
    if (state == null) throw Exception('Cannot reach server right now.');
    final res = await http
        .post(Uri.parse('$serverUrl$path'), headers: _headers(json: true), body: jsonEncode(body))
        .timeout(timeout);
    _captureCookie(res);
    if (res.statusCode == 401) {
      sessionExpired = true;
      _notify();
      throw Exception('Session expired. Please sign in again.');
    }
    final data = _safeJson(res.body);
    if (res.statusCode == 200 && data != null && data['ok'] != false) {
      return data;
    }
    throw Exception((data?['error'] ?? 'Request failed (HTTP ${res.statusCode})').toString());
  }

  Future<String?> postDirect(String path, Map<String, dynamic> body) async {
    if (offlineDemo || serverUrl.isEmpty) return null;
    try {
      final state = await _refreshSession();
      if (state == false) return 'Session expired. Reconnect to save on server.';
      if (state == null) return 'Server unreachable right now.';
      final res = await http
          .post(Uri.parse('$serverUrl$path'), headers: _headers(json: true), body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      final data = _safeJson(res.body);
      if (res.statusCode == 200 && data?['ok'] == true) {
        _bumpDataVersion();
        return null;
      }
      return (data?['error'] ?? 'Request failed (HTTP ${res.statusCode})').toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<String> testConnection() async {
    if (offlineDemo) return 'Running in Offline Demo Mode (local SQLite only).';
    if (serverUrl.isEmpty) return 'No server URL configured.';
    final sw = Stopwatch()..start();
    final state = await _refreshSession();
    sw.stop();
    if (state == true) return 'Connected OK (${sw.elapsedMilliseconds} ms) • $storeName';
    if (state == false) return 'Server reached (${sw.elapsedMilliseconds} ms), session expired. Please sign in again.';
    return 'Cannot reach server. Check internet connection & URL.';
  }

  Future<Map<String, dynamic>?> checkForUpdates({required bool isWindows}) async {
    if (serverUrl.isEmpty) return null;
    try {
      final root = serverUrl.replaceAll(RegExp(r'/index\.php$'), '');
      final res = await http.get(Uri.parse('$root/mobile.php?${isWindows ? 'pc=1' : 'update=1'}')).timeout(const Duration(seconds: 10));
      return res.statusCode == 200 ? _safeJson(res.body) : null;
    } catch (_) {
      return null;
    }
  }

  Future<SyncResult> syncAll({bool forcePull = false}) async {
    if (offlineDemo) return const SyncResult(message: 'Offline Demo Mode (local SQLite only).');
    if (isSyncing) return const SyncResult(message: 'Sync already in progress…');

    isSyncing = true;
    _notify();
    var sMeds = 0, sCust = 0, sRec = 0, sSales = 0, sTemp = 0, sMut = 0, errs = 0;
    var catalogOk = false;

    try {
      final sessState = await _refreshSession();
      if (sessState == false) {
        final msg = lastSyncMessage?.isNotEmpty == true ? lastSyncMessage! : 'Session expired. Tap Reconnect to resume syncing.';
        return SyncResult(sessionExpired: true, message: msg);
      }
      if (sessState == null) {
        return const SyncResult(message: 'Server unreachable right now. Everything is saved offline.');
      }

      for (final row in await LocalDb.instance.getPendingMedicines(status: 'PENDING')) {
        final uuid = row['client_uuid'].toString();
        final localId = row['local_med_id'] as int;
        try {
          final res = await http
              .post(Uri.parse('$serverUrl/api/medicines'), headers: _headers(json: true), body: row['payload'].toString())
              .timeout(const Duration(seconds: 15));
          if (res.statusCode == 401) {
            sessionExpired = true;
            return const SyncResult(sessionExpired: true, message: 'Session expired while syncing.');
          }
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            await LocalDb.instance.markMedicineSynced(uuid, localId, int.tryParse(body?['id']?.toString() ?? ''));
            sMeds++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            await LocalDb.instance.markMedicineError(uuid, body['error']?.toString() ?? 'Rejected');
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      for (final c in await LocalDb.instance.getCustomers(syncStatus: 'PENDING')) {
        try {
          final openBal = (c['opening_balance'] as num?)?.toDouble() ?? 0.0;
          final res = await http
              .post(
                Uri.parse('$serverUrl/api/customers'),
                headers: _headers(json: true),
                body: jsonEncode({
                  'name': c['name'],
                  'phone': c['phone'],
                  if (openBal > 0) 'opening': openBal,
                }),
              )
              .timeout(const Duration(seconds: 12));
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            await LocalDb.instance.markCustomerSynced(c['id'] as int, int.tryParse(body?['id'].toString() ?? '') ?? 0);
            sCust++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            lastSyncError = body['error']?.toString() ?? 'Customer rejected';
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      for (final r in await LocalDb.instance.getReceivingQueue(status: 'PENDING')) {
        final uuid = r['client_uuid'].toString();
        try {
          final res = await http
              .post(Uri.parse('$serverUrl/api/receiving'), headers: _headers(json: true), body: r['payload'].toString())
              .timeout(const Duration(seconds: 20));
          if (res.statusCode == 401) {
            sessionExpired = true;
            return const SyncResult(sessionExpired: true, message: 'Session expired while syncing.');
          }
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            await LocalDb.instance.markReceivingSynced(uuid);
            sRec++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            await LocalDb.instance.markReceivingError(uuid, body['error']?.toString() ?? 'Rejected');
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      for (final row in await LocalDb.instance.getQueue(status: 'PENDING')) {
        final uuid = row['client_uuid'].toString();
        try {
          final res = await http
              .post(Uri.parse('$serverUrl/api/sales'), headers: _headers(json: true), body: row['payload'].toString())
              .timeout(const Duration(seconds: 20));
          if (res.statusCode == 401) {
            sessionExpired = true;
            return const SyncResult(sessionExpired: true, message: 'Session expired while syncing.');
          }
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            await LocalDb.instance.markSaleSynced(uuid, body?['invoice_no']?.toString());
            sSales++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            await LocalDb.instance.markSaleError(uuid, body['error']?.toString() ?? 'Rejected');
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      for (final row in await LocalDb.instance.getTemperatureLogs(status: 'PENDING')) {
        final uuid = row['client_uuid'].toString();
        try {
          final res = await http
              .post(
                Uri.parse('$serverUrl/api/temperature'),
                headers: _headers(json: true),
                body: jsonEncode({
                  'client_uuid': uuid,
                  'zone': row['zone'],
                  'reading_c': row['reading_c'].toString(),
                  'corrective_action': row['note'],
                  'recorded_at': row['created_at']
                }),
              )
              .timeout(const Duration(seconds: 12));
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            await LocalDb.instance.markTempSynced(uuid);
            sTemp++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            await LocalDb.instance.markTempError(uuid, body['error']?.toString() ?? 'Rejected');
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      // Flush generic App->Web mutations (Udhar entries, expenses, suppliers, deletes, stock adjustments, recalls, returns, patients, settings, staff).
      // Flushed BEFORE refreshCatalog() so the web DB is always updated first and never overwrites local changes.
      for (final row in await LocalDb.instance.getMutations(status: 'PENDING')) {
        final uuid = row['client_uuid'].toString();
        final endpoint = row['endpoint'].toString();
        final payloadStr = row['payload'].toString();
        Map<String, dynamic> meta = {};
        try {
          final m = jsonDecode(row['meta'].toString());
          if (m is Map<String, dynamic>) meta = m;
        } catch (_) {}

        // If a ledger entry references a customer whose server_id isn't assigned yet, wait for customer sync.
        if (endpoint == '/api/customers/ledger') {
          try {
            final pMap = jsonDecode(payloadStr) as Map<String, dynamic>;
            final cid = int.tryParse((pMap['customer_id'] ?? '').toString()) ?? 0;
            if (cid <= 0) continue;
          } catch (_) {}
        }

        try {
          final res = await http
              .post(Uri.parse('$serverUrl$endpoint'), headers: _headers(json: true), body: payloadStr)
              .timeout(const Duration(seconds: 18));
          if (res.statusCode == 401) {
            sessionExpired = true;
            return const SyncResult(sessionExpired: true, message: 'Session expired while syncing.');
          }
          final body = _safeJson(res.body);
          if (res.statusCode == 200 && body?['ok'] == true) {
            final srvId = int.tryParse(body?['id']?.toString() ?? '');
            if (srvId != null && srvId > 0) {
              if (endpoint == '/api/expenses' && meta['local_expense_id'] != null) {
                await LocalDb.instance.setExpenseServerId(int.parse(meta['local_expense_id'].toString()), srvId);
              } else if (endpoint == '/api/suppliers' && meta['local_supplier_id'] != null) {
                await LocalDb.instance.setSupplierServerId(int.parse(meta['local_supplier_id'].toString()), srvId);
              } else if (endpoint == '/api/patient' && meta['local_patient_id'] != null) {
                await LocalDb.instance.setPatientServerId(int.parse(meta['local_patient_id'].toString()), srvId);
              }
            }
            await LocalDb.instance.markMutationSynced(uuid);
            sMut++;
          } else if (_isValidationError(res.statusCode) && body != null) {
            final err = body['error']?.toString() ?? 'Rejected (HTTP ${res.statusCode})';
            await LocalDb.instance.markMutationError(uuid, err);
            lastSyncError = err;
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      catalogOk = await refreshCatalog();

      final parts = <String>[
        if (sSales > 0) '$sSales sale(s)',
        if (sMeds > 0) '$sMeds item(s)',
        if (sRec > 0) '$sRec batch(es)',
        if (sCust > 0) '$sCust customer(s)',
        if (sTemp > 0) '$sTemp temp log(s)',
        if (sMut > 0) '$sMut change(s)',
      ];
      final msg = (parts.isEmpty ? 'Up to date' : 'Synced ${parts.join(', ')}') +
          (errs > 0 ? ' • $errs need review' : '') +
          (catalogOk
              ? (lastSyncError != null ? ' • Note: $lastSyncError' : ' • Live synced')
              : serverOutdated
                  ? ' • Update website files for full sync'
                  : ' • ${lastSyncError ?? 'Could not load website data'}');
      lastSyncMessage = msg;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_sync_msg', msg);
      return SyncResult(
        syncedSales: sSales,
        syncedMeds: sMeds,
        syncedCustomers: sCust,
        syncedReceiving: sRec,
        syncedTemps: sTemp,
        syncedMutations: sMut,
        errors: errs,
        catalogUpdated: catalogOk,
        message: msg,
      );
    } finally {
      isSyncing = false;
      _notify();
    }
  }
}
