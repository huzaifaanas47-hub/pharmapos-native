import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../db/local_db.dart';

class SyncResult {
  final int syncedSales;
  final int syncedTemps;
  final int errors;
  final bool catalogUpdated;
  final String message;

  const SyncResult({
    this.syncedSales = 0,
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
  String storeName = 'PharmaPOS';
  String plan = '';
  String planStatus = '';
  String trialEndsAt = '';
  bool offlineDemo = false;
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
    storeName = prefs.getString('store_name') ?? 'PharmaPOS';
    plan = prefs.getString('plan') ?? '';
    planStatus = prefs.getString('plan_status') ?? '';
    trialEndsAt = prefs.getString('trial_ends_at') ?? '';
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
      if (cameBack && isLoggedIn && !offlineDemo) {
        syncAll();
      }
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (isOnline && isLoggedIn && !offlineDemo) {
        syncAll();
      }
    });
  }

  bool get isLoggedIn => offlineDemo || (_cookie.isNotEmpty && serverUrl.isNotEmpty);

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

  static bool _hasNet(List<ConnectivityResult> r) =>
      r.any((e) => e != ConnectivityResult.none);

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
      if (p.startsWith('pharmapos=')) {
        _cookie = p;
      }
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
    storeName = 'Demo Pharmacy';
    plan = 'DEMO';
    planStatus = 'TRIAL';
    trialEndsAt = '';
    await LocalDb.instance.seedDemoCatalog();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('offline_demo', true);
    await prefs.setString('username', username);
    await prefs.setString('full_name', fullName);
    await prefs.setString('store_name', storeName);
    _notify();
  }

  Future<String?> login({
    required String baseUrl,
    required String user,
    required String password,
  }) async {
    var base = _cleanBase(baseUrl);
    if (base.isEmpty || (!base.startsWith('http://') && !base.startsWith('https://'))) {
      return 'Enter your full server URL (e.g. https://yoursite.com/pa1/index.php).';
    }
    try {
      // 1. Fetch login page for session cookie + CSRF token (auto-fallback to /index.php on 404)
      var getRes = await http.get(Uri.parse('$base/login')).timeout(const Duration(seconds: 15));
      if (getRes.statusCode == 404 && !base.endsWith('/index.php')) {
        final withIndex = '$base/index.php';
        final retryRes = await http.get(Uri.parse('$withIndex/login')).timeout(const Duration(seconds: 15));
        if (retryRes.statusCode == 200) {
          base = withIndex;
          getRes = retryRes;
        }
      }
      if (getRes.statusCode != 200) {
        return 'Cannot reach login page (HTTP ${getRes.statusCode}). Check Server URL.';
      }
      _captureCookie(getRes);
      final csrfMatch = RegExp(r'name="_csrf"\s+value="([^"]+)"').firstMatch(getRes.body);
      final formCsrf = csrfMatch?.group(1) ?? '';

      // 2. Submit login form
      final client = http.Client();
      final req = http.Request('POST', Uri.parse('$base/login'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/x-www-form-urlencoded'
        ..headers['Cookie'] = _cookie
        ..bodyFields = {
          '_csrf': formCsrf,
          'username': user.trim(),
          'password': password,
        };
      final streamed = await client.send(req).timeout(const Duration(seconds: 15));
      final postRes = await http.Response.fromStream(streamed);
      client.close();
      _captureCookie(postRes);

      if (postRes.statusCode != 302 && postRes.statusCode != 303 && postRes.statusCode != 200) {
        return 'Login failed (HTTP ${postRes.statusCode}). Check server URL.';
      }

      // 3. Verify via /api/session (also loads pharmacy name + plan)
      final sessRes = await http
          .get(Uri.parse('$base/api/session'), headers: _headers())
          .timeout(const Duration(seconds: 15));
      if (sessRes.statusCode == 403) {
        try {
          final b = jsonDecode(sessRes.body) as Map<String, dynamic>;
          return (b['error'] ?? 'Subscription expired or suspended.').toString();
        } catch (_) {
          return 'Subscription expired or suspended. Contact Super Admin.';
        }
      }
      if (sessRes.statusCode != 200) {
        return 'Invalid username or password.';
      }
      final sess = jsonDecode(sessRes.body) as Map<String, dynamic>;
      if (sess['ok'] != true) {
        return (sess['error'] ?? 'Invalid username or password.').toString();
      }

      _csrf = (sess['csrf'] ?? '').toString();
      serverUrl = base;
      username = (sess['username'] ?? user).toString();
      fullName = (sess['full_name'] ?? username).toString();
      final sn = (sess['store_name'] ?? '').toString().trim();
      storeName = sn.isNotEmpty ? sn : 'PharmaPOS';
      plan = (sess['plan'] ?? '').toString();
      planStatus = (sess['status'] ?? '').toString();
      trialEndsAt = (sess['trial_ends_at'] ?? '').toString();
      offlineDemo = false;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('server_url', serverUrl);
      await prefs.setString('username', username);
      await prefs.setString('full_name', fullName);
      await prefs.setString('store_name', storeName);
      await prefs.setString('plan', plan);
      await prefs.setString('plan_status', planStatus);
      await prefs.setString('trial_ends_at', trialEndsAt);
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('session_cookie');
    await prefs.remove('csrf_token');
    await prefs.setBool('offline_demo', false);
    _notify();
  }

  Future<bool> _refreshSession() async {
    if (serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http
          .get(Uri.parse('$serverUrl/api/session'), headers: _headers())
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true) return false;
      _csrf = (data['csrf'] ?? _csrf).toString();
      final sn = (data['store_name'] ?? '').toString().trim();
      if (sn.isNotEmpty) storeName = sn;
      if (data['plan'] != null) plan = data['plan'].toString();
      if (data['status'] != null) planStatus = data['status'].toString();
      if (data['trial_ends_at'] != null) trialEndsAt = data['trial_ends_at'].toString();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('csrf_token', _csrf);
      await prefs.setString('store_name', storeName);
      await prefs.setString('plan', plan);
      await prefs.setString('plan_status', planStatus);
      await prefs.setString('trial_ends_at', trialEndsAt);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> refreshCatalog() async {
    if (offlineDemo || serverUrl.isEmpty || _cookie.isEmpty) return false;
    try {
      final res = await http
          .get(Uri.parse('$serverUrl/api/catalog'), headers: _headers())
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true || data['items'] is! List) return false;
      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      await LocalDb.instance.replaceMedicines(items);
      lastSyncAt = DateTime.now().toIso8601String();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_sync_at', lastSyncAt!);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<SyncResult> syncAll() async {
    if (offlineDemo) {
      return const SyncResult(message: 'Running in Offline Demo mode (local SQLite only).');
    }
    if (isSyncing) {
      return const SyncResult(message: 'Sync already in progress…');
    }
    if (!isOnline) {
      return const SyncResult(message: 'No internet connection. Changes stay safely queued offline.');
    }

    isSyncing = true;
    _notify();
    int syncedSales = 0;
    int syncedTemps = 0;
    int errors = 0;
    bool catalogOk = false;

    try {
      final okSession = await _refreshSession();
      if (!okSession) {
        return const SyncResult(message: 'Session expired or subscription paused. Sign in again to sync.');
      }

      // 1. Push pending sales
      final sales = await LocalDb.instance.getQueue(status: 'PENDING');
      for (final row in sales) {
        final uuid = row['client_uuid'].toString();
        final payload = jsonDecode(row['payload'].toString()) as Map<String, dynamic>;
        try {
          final res = await http
              .post(
                Uri.parse('$serverUrl/api/sales'),
                headers: _headers(json: true),
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 20));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markSaleSynced(uuid, body['invoice_no']?.toString());
            syncedSales++;
          } else {
            await LocalDb.instance.markSaleError(uuid, body['error']?.toString() ?? 'Rejected by server');
            errors++;
          }
        } catch (_) {
          break;
        }
      }

      // 2. Push pending temperature logs
      final temps = await LocalDb.instance.getTemperatureLogs(status: 'PENDING');
      for (final row in temps) {
        final uuid = row['client_uuid'].toString();
        try {
          final res = await http
              .post(
                Uri.parse('$serverUrl/api/temperature'),
                headers: _headers(json: true),
                body: jsonEncode({
                  'client_uuid': uuid,
                  'zone': row['zone'],
                  'reading_c': row['reading_c'],
                  'note': row['note'],
                }),
              )
              .timeout(const Duration(seconds: 15));
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          if (res.statusCode == 200 && body['ok'] == true) {
            await LocalDb.instance.markTempSynced(uuid);
            syncedTemps++;
          } else {
            await LocalDb.instance.markTempError(uuid, body['error']?.toString() ?? 'Rejected');
            errors++;
          }
        } catch (_) {
          break;
        }
      }

      // 3. Refresh catalog
      catalogOk = await refreshCatalog();

      return SyncResult(
        syncedSales: syncedSales,
        syncedTemps: syncedTemps,
        errors: errors,
        catalogUpdated: catalogOk,
        message: 'Synced $syncedSales sale(s), $syncedTemps temp log(s)'
            '${errors > 0 ? ', $errors need review' : ''}'
            '${catalogOk ? ' • Catalog updated' : ''}.',
      );
    } finally {
      isSyncing = false;
      _notify();
    }
  }
}
