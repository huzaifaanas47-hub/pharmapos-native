import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../db/local_db.dart';

class SyncResult {
  final int syncedSales;
  final int syncedMeds;
  final int syncedCustomers;
  final int syncedReceiving;
  final int syncedTemps;
  final int errors;
  final bool catalogUpdated;
  final String message;

  const SyncResult({
    this.syncedSales = 0,
    this.syncedMeds = 0,
    this.syncedCustomers = 0,
    this.syncedReceiving = 0,
    this.syncedTemps = 0,
    this.errors = 0,
    this.catalogUpdated = false,
    required this.message,
  });
}

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _timer;
  bool isSyncing = false;
  bool isOnline = false;
  String? lastSyncAt;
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
  bool serverOutdated = false;
  String _cookie = '';
  String _csrf = '';

  final List<void Function()> _listeners = [];
  void addListener(void Function() cb) => _listeners.add(cb);
  void removeListener(void Function() cb) => _listeners.remove(cb);
  void _notify() {
    for (final cb in List.of(_listeners)) {
      cb();
    }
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
    offlineDemo = prefs.getBool('offline_demo') ?? false;
    _cookie = prefs.getString('session_cookie') ?? '';
    _csrf = prefs.getString('csrf_token') ?? '';
    lastSyncAt = prefs.getString('last_sync_at');

    final conn = await _connectivity.checkConnectivity();
    isOnline = _hasNet(conn);

    _sub?.cancel();
    _sub = _connectivity.onConnectivityChanged.listen((results) {
      final nowOnline = _hasNet(results);
      final cameBack = !isOnline && nowOnline;
      isOnline = nowOnline;
      _notify();
      if (cameBack && isLoggedIn && !offlineDemo) syncAll();
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (isOnline && isLoggedIn && !offlineDemo) syncAll();
    });
  }

  bool get isLoggedIn => offlineDemo || (_cookie.isNotEmpty && serverUrl.isNotEmpty);

  void updateLocalStoreName(String name) {
    if (name.trim().isNotEmpty) {
      storeName = name.trim();
      _notify();
    }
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

  void _captureCookie(http.Response res) {
    final raw = res.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final parts = raw.split(',').map((s) => s.split(';').first.trim()).where((s) => s.contains('='));
    for (final p in parts) {
      if (p.startsWith('pharmapos=')) _cookie = p;
    }
  }

  Map<String, String> _headers({bool json = false}) => {
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (_cookie.isNotEmpty) 'Cookie': _cookie,
        if (_csrf.isNotEmpty) 'X-CSRF-Token': _csrf,
      };

  Future<void> startOfflineDemo() async {
    offlineDemo = true;
    username = 'demo';
    fullName = 'Demo Pharmacist';
    role = 'ADMIN';
    storeName = 'Demo Pharmacy';
    plan = 'DEMO';
    planStatus = 'TRIAL';
    trialEndsAt = '';
    referralCode = 'DEM1234';
    await LocalDb.instance.seedDemoCatalog();
    await LocalDb.instance.saveStoreSettings({'store_name': storeName, 'address': 'Main Market, Lahore', 'phone': '0300-1234567', 'drug_license_no': 'DL-DEMO-01', 'license_expiry': '2028-12-31', 'license_type': 'FORM_9_PHARMACY'});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('offline_demo', true);
    await prefs.setString('username', username);
    await prefs.setString('full_name', fullName);
    await prefs.setString('store_name', storeName);
    await prefs.setString('referral_code', referralCode);
    _notify();
  }

  Future<String?> login({required String baseUrl, required String user, required String password}) async {
    var base = _cleanBase(baseUrl);
    if (base.isEmpty || (!base.startsWith('http://') && !base.startsWith('https://'))) {
      return 'Enter your full server URL (e.g. https://yoursite.com/pa1/index.php).';
    }
    try {
      var getRes = await http.get(Uri.parse('$base/login')).timeout(const Duration(seconds: 15));
      if (getRes.statusCode == 404 && !base.endsWith('/index.php')) {
        final withIndex = '$base/index.php';
        final retryRes = await http.get(Uri.parse('$withIndex/login')).timeout(const Duration(seconds: 15));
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
      final streamed = await client.send(req).timeout(const Duration(seconds: 15));
      final postRes = await http.Response.fromStream(streamed);
      client.close();
      _captureCookie(postRes);

      if (postRes.statusCode != 302 && postRes.statusCode != 303 && postRes.statusCode != 200) {
        return 'Login failed (HTTP ${postRes.statusCode}).';
      }

      final sessRes = await http.get(Uri.parse('$base/api/session'), headers: _headers()).timeout(const Duration(seconds: 15));
      if (sessRes.statusCode == 403) {
        try {
          final b = jsonDecode(sessRes.body) as Map<String, dynamic>;
          return (b['error'] ?? 'Subscription expired or suspended.').toString();
        } catch (_) {
          return 'Subscription expired or suspended.';
        }
      }
      if (sessRes.statusCode != 200) return 'Invalid username or password.';
      final sess = jsonDecode(sessRes.body) as Map<String, dynamic>;
      if (sess['ok'] != true) return (sess['error'] ?? 'Invalid username or password.').toString();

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

      await refreshCatalog();
      _notify();
      return null;
    } catch (e) {
      return 'Connection error: $e';
    }
  }

  Future<void> logout() async {
    _cookie = '';
    _csrf = '';
    offlineDemo = false;
    username = '';
    fullName = '';
    plan = '';
    planStatus = '';
    trialEndsAt = '';
    referralCode = '';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('session_cookie');
    await prefs.remove('csrf_token');
    await prefs.setBool('offline_demo', false);
    _notify();
  }

  Future<bool> _refreshSession() async {
    if (serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http.get(Uri.parse('$serverUrl/api/session'), headers: _headers()).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true) return false;
      _csrf = (data['csrf'] ?? _csrf).toString();
      final sn = (data['store_name'] ?? '').toString().trim();
      if (sn.isNotEmpty) storeName = sn;
      if (data['plan'] != null) plan = data['plan'].toString();
      if (data['status'] != null) planStatus = data['status'].toString();
      if (data['trial_ends_at'] != null) trialEndsAt = data['trial_ends_at'].toString();
      if (data['referral_code'] != null) referralCode = data['referral_code'].toString();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('csrf_token', _csrf);
      await prefs.setString('store_name', storeName);
      await prefs.setString('plan', plan);
      await prefs.setString('plan_status', planStatus);
      await prefs.setString('trial_ends_at', trialEndsAt);
      await prefs.setString('referral_code', referralCode);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Pulls catalog + store settings + qualified persons + customers + suppliers in one call.
  Future<bool> refreshCatalog() async {
    if (offlineDemo || serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http.get(Uri.parse('$serverUrl/api/catalog'), headers: _headers()).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true || data['items'] is! List) return false;
      await LocalDb.instance.replaceMedicines((data['items'] as List).cast<Map<String, dynamic>>());
      if (data['store'] is Map) {
        final st = Map<String, dynamic>.from(data['store'] as Map);
        await LocalDb.instance.saveStoreSettings(st);
        final sn = (st['store_name'] ?? '').toString().trim();
        if (sn.isNotEmpty) storeName = sn;
      }
      if (data['qps'] is List) {
        await LocalDb.instance.replaceQualifiedPersons((data['qps'] as List).cast<Map<String, dynamic>>());
      }
      if (data['customers'] is List) {
        await LocalDb.instance.mergeServerCustomers((data['customers'] as List).cast<Map<String, dynamic>>());
      }
      if (data['suppliers'] is List) {
        await LocalDb.instance.replaceSuppliers((data['suppliers'] as List).cast<Map<String, dynamic>>());
      }
      final snap = await http.get(Uri.parse('$serverUrl/api/snapshot'), headers: _headers()).timeout(const Duration(seconds: 30));
      serverOutdated = snap.statusCode == 404;
      if (snap.statusCode != 200) return false;
      final all = jsonDecode(snap.body) as Map<String, dynamic>;
      if (all['ok'] != true) return false;
      await LocalDb.instance.importServerData(all);
      final name = ((all['store'] as Map?)?['store_name'] ?? '').toString().trim();
      if (name.isNotEmpty) storeName = name;
      lastSyncAt = DateTime.now().toIso8601String();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_sync_at', lastSyncAt!);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> postDirect(String path, Map<String, dynamic> body) async {
    if (offlineDemo || !isOnline || serverUrl.isEmpty) return null;
    try {
      await _refreshSession();
      final res = await http.post(Uri.parse('$serverUrl$path'), headers: _headers(json: true), body: jsonEncode(body)).timeout(const Duration(seconds: 15));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['ok'] == true) return null;
      return (data['error'] ?? 'Request failed').toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<SyncResult> syncAll() async {
    if (offlineDemo) return const SyncResult(message: 'Offline Demo Mode (local SQLite only).');
    if (isSyncing) return const SyncResult(message: 'Sync already in progress…');
    if (!isOnline) return const SyncResult(message: 'No internet connection. Everything is saved offline.');

    isSyncing = true;
    _notify();
    var sMeds = 0, sCust = 0, sRec = 0, sSales = 0, sTemp = 0, errs = 0;
    var catalogOk = false;

    try {
      if (!await _refreshSession()) return const SyncResult(message: 'Session expired or paused. Sign in again to sync.');

      for (final row in await LocalDb.instance.getPendingMedicines(status: 'PENDING')) {
        final uuid = row['client_uuid'].toString();
        final localId = row['local_med_id'] as int;
        try {
          final res = await http.post(Uri.parse('$serverUrl/api/medicines'), headers: _headers(json: true), body: row['payload'].toString()).timeout(const Duration(seconds: 20));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markMedicineSynced(uuid, localId, int.tryParse(body['id']?.toString() ?? ''));
            sMeds++;
          } else {
            await LocalDb.instance.markMedicineError(uuid, body['error']?.toString() ?? 'Rejected');
            errs++;
          }
        } catch (_) {
          break;
        }
      }

      for (final c in await LocalDb.instance.getCustomers(syncStatus: 'PENDING')) {
        try {
          final res = await http.post(Uri.parse('$serverUrl/api/customers'), headers: _headers(json: true), body: jsonEncode({'name': c['name'], 'phone': c['phone']})).timeout(const Duration(seconds: 15));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markCustomerSynced(c['id'] as int, int.tryParse(body['id'].toString()) ?? 0);
            sCust++;
          }
        } catch (_) {
          break;
        }
      }

      for (final r in await LocalDb.instance.getReceivingQueue(status: 'PENDING')) {
        final uuid = r['client_uuid'].toString();
        try {
          final res = await http.post(Uri.parse('$serverUrl/api/receiving'), headers: _headers(json: true), body: r['payload'].toString()).timeout(const Duration(seconds: 20));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markReceivingSynced(uuid);
            sRec++;
          } else {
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
          final res = await http.post(Uri.parse('$serverUrl/api/sales'), headers: _headers(json: true), body: row['payload'].toString()).timeout(const Duration(seconds: 20));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markSaleSynced(uuid, body['invoice_no']?.toString());
            sSales++;
          } else {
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
          final res = await http.post(
            Uri.parse('$serverUrl/api/temperature'),
            headers: _headers(json: true),
            body: jsonEncode({'client_uuid': uuid, 'zone': row['zone'], 'reading_c': row['reading_c'].toString(), 'corrective_action': row['note'], 'recorded_at': row['created_at']}),
          ).timeout(const Duration(seconds: 15));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markTempSynced(uuid);
            sTemp++;
          } else {
            await LocalDb.instance.markTempError(uuid, body['error']?.toString() ?? 'Rejected');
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
      ];
      return SyncResult(
        syncedSales: sSales,
        syncedMeds: sMeds,
        syncedCustomers: sCust,
        syncedReceiving: sRec,
        syncedTemps: sTemp,
        errors: errs,
        catalogUpdated: catalogOk,
        message: (parts.isEmpty ? 'Up to date' : 'Synced ${parts.join(', ')}') + (errs > 0 ? ' • $errs need review' : '') + (catalogOk ? ' • Data refreshed' : serverOutdated ? ' • Update the website files to see bills and udhar' : ' • Could not load website data'),
      );
    } finally {
      isSyncing = false;
      _notify();
    }
  }
}
