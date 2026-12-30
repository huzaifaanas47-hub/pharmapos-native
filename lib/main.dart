import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'db/local_db.dart';
import 'screens/accounts_screen.dart';
import 'screens/bills_screen.dart';
import 'screens/compliance_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/receiving_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/scanner.dart';
import 'update.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/patients_screen.dart';
import 'services/sync_service.dart';
import 'theme.dart';
import 'utils/export_util.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalDb.instance.db;
  await SyncService.instance.init();
  runApp(const PharmaPosApp());
}

class PharmaPosApp extends StatelessWidget {
  const PharmaPosApp({super.key});

  ThemeData _darkTheme() => ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.accent,
          secondary: AppColors.indigo,
          surface: AppColors.surface,
          error: AppColors.bad,
        ),
        visualDensity: VisualDensity.standard,
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))),
        navigationRailTheme: NavigationRailThemeData(indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), indicatorColor: AppColors.accent.withOpacity(0.18)),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.field,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.accent, width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        cardTheme: CardThemeData(
          color: AppColors.card,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.border)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.border)),
        ),
      );

  ThemeData _lightTheme() => ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF0F766E),
          secondary: AppColors.indigo,
          surface: Colors.white,
          error: Color(0xFFDC2626),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE2E8F0))),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppColors.themeMode,
      builder: (_, mode, __) => MaterialApp(
        title: 'PharmaPOS',
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: _lightTheme(),
        darkTheme: _darkTheme(),
        home: const _RootGate(),
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate();
  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  final sync = SyncService.instance;
  void _onSync() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    sync.addListener(_onSync);
    appMode.addListener(_onSync);
    SharedPreferences.getInstance().then((p) => appMode.value = p.getString('app_mode'));
    if (Platform.isWindows) ScanHost.startRelay();
    WidgetsBinding.instance.addPostFrameCallback((_) => checkForUpdate(context));
  }

  @override
  void dispose() {
    sync.removeListener(_onSync);
    appMode.removeListener(_onSync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isAndroid && appMode.value == 'scan') return const PhoneScannerPage();
    if (Platform.isAndroid && appMode.value == null) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('How will you use this phone?', style: TextStyle(fontSize: 20)),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: () => setMode('scan'), icon: const Icon(Icons.qr_code_scanner), label: const Text('Scanner only')),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => setMode('pos'), icon: const Icon(Icons.point_of_sale), label: const Text('Full POS')),
          ]),
        ),
      );
    }
    return sync.isLoggedIn ? const HomeShell() : const LoginScreen();
  }
}

/* ---------------- LOGIN ---------------- */
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _urlCtrl = TextEditingController(text: SyncService.instance.serverUrl);
  final _userCtrl = TextEditingController(text: SyncService.instance.username);
  final _passCtrl = TextEditingController();
  bool _busy = false;
  bool _hidePass = true;
  String? _error;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await SyncService.instance.login(
      baseUrl: _urlCtrl.text,
      user: _userCtrl.text,
      password: _passCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.7, -0.8),
            radius: 1.4,
            colors: isDark ? const [Color(0xFF131B35), AppColors.bg] : const [Color(0xFFE0F2FE), Color(0xFFF1F5F9)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Container(
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: isDark ? AppColors.border : const Color(0xFFCBD5E1)),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.45 : 0.1), blurRadius: 40, offset: const Offset(0, 18))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const AppLogo(size: 52, radius: 14),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('PharmaPOS Native', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
                              Text('v3.6 • Complete PC & Android Suite', style: TextStyle(fontSize: 12, color: Theme.of(context).textTheme.bodySmall?.color)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (_error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.14), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.bad.withOpacity(0.4))),
                        child: Text(_error!, style: const TextStyle(color: AppColors.bad, fontSize: 13)),
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextField(
                      controller: _urlCtrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Server URL',
                        hintText: 'https://yoursite.com/pa1/index.php',
                        helperText: 'Auto-tries /index.php if omitted',
                        prefixIcon: Icon(Icons.cloud_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'Username or Email', prefixIcon: Icon(Icons.person_outline))),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: _hidePass,
                      onSubmitted: (_) => _signIn(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_hidePass ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _hidePass = !_hidePass),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _signIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: const Color(0xFF041320),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(_busy ? 'Connecting…' : 'Sign In & Sync', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                    if (Platform.isAndroid)
                      TextButton.icon(
                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PhoneScannerPage())),
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Use as scanner'),
                      ),
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => SyncService.instance.startOfflineDemo(),
                      icon: const Icon(Icons.offline_bolt_outlined, color: AppColors.ok),
                      label: const Text('Try Offline Demo Mode (SQLite)', style: TextStyle(color: AppColors.ok)),
                      style: OutlinedButton.styleFrom(side: BorderSide(color: AppColors.ok.withOpacity(0.45)), padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ---------------- MAIN SHELL ---------------- */
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  int _pending = 0;
  int _errors = 0;
  final sync = SyncService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sync.addListener(_refresh);
    _refresh();
    // Automatically sync in background on launch when signed in
    if (!sync.offlineDemo && sync.isLoggedIn && sync.autoSync) {
      Future.microtask(() async {
        await sync.syncAll();
        await _refresh();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !sync.offlineDemo && sync.isLoggedIn && sync.autoSync && !sync.sessionExpired) {
      sync.syncAll().then((_) => _refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sync.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final p = await LocalDb.instance.pendingCount();
    final e = await LocalDb.instance.errorCount();
    if (mounted) {
      setState(() {
        _pending = p;
        _errors = e;
      });
    }
  }

  Future<void> _manualSync() async {
    final r = await sync.syncAll();
    await _refresh();
    if (!mounted) return;
    showAppToast(context, r.message, isError: r.sessionExpired || r.errors > 0);
  }

  Future<void> _showReconnectDialog() async {
    final urlCtrl = TextEditingController(text: sync.serverUrl);
    final userCtrl = TextEditingController(text: sync.username);
    final passCtrl = TextEditingController();
    String? err;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              AppLogo(size: 32, radius: 9),
              SizedBox(width: 10),
              Text('Reconnect Session', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(err!, style: const TextStyle(color: AppColors.bad, fontSize: 12.5)),
                  ),
                TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'Server URL', isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'Username / Email', isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password', isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        err = null;
                      });
                      final res = await sync.login(baseUrl: urlCtrl.text, user: userCtrl.text, password: passCtrl.text);
                      if (!ctx.mounted) return;
                      if (res == null) {
                        Navigator.pop(ctx);
                        await _refresh();
                        if (mounted) showAppToast(context, 'Reconnected & synced!');
                      } else {
                        setD(() {
                          busy = false;
                          err = res;
                        });
                      }
                    },
              child: Text(busy ? 'Connecting…' : 'Sign In & Sync'),
            ),
          ],
        ),
      ),
    );
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final desktop = w >= 1080;
    final tablet = w >= 680 && !desktop;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = Theme.of(context).colorScheme.surface;

    final pages = [
      DashboardScreen(onNavigate: _go, onSync: _manualSync),
      PosScreen(onChanged: _refresh),
      BillsScreen(onChanged: _refresh),
      InventoryScreen(onChanged: _refresh),
      ReceivingScreen(onChanged: _refresh),
      AccountsScreen(onChanged: _refresh),
      ComplianceScreen(onSync: _manualSync, onChanged: _refresh),
      const ReportsScreen(),
      SettingsScreen(onChanged: _refresh),
      PatientsScreen(store: sync.storeName, onSell: () => _go(1)),
    ];
    final items = const [
      (Icons.dashboard_outlined, Icons.dashboard, 'Dashboard', 'Home', 'MAIN'),
      (Icons.point_of_sale_outlined, Icons.point_of_sale, 'POS Counter', 'POS', 'MAIN'),
      (Icons.receipt_long_outlined, Icons.receipt_long, 'Bills & Returns', 'Bills', 'MAIN'),
      (Icons.people_outline, Icons.people, 'Patients', 'Rx', 'MAIN'),
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Accounts & Udhar', 'Udhar', 'MAIN'),
      (Icons.download_outlined, Icons.download, 'Stock Receiving', 'Stock', 'ITEMS & STOCK'),
      (Icons.inventory_2_outlined, Icons.inventory_2, 'Items & Batches', 'Items', 'ITEMS & STOCK'),
      (Icons.shield_outlined, Icons.shield, 'Compliance & Sync', 'Rules', 'COMPLIANCE'),
      (Icons.analytics_outlined, Icons.analytics, 'Reports & P&L', 'Stats', 'COMPLIANCE'),
      (Icons.settings_outlined, Icons.settings, 'Settings', 'Setup', 'SYSTEM'),
    ];
    // Map visual sidebar order back to `pages` array indices cleanly.
    const pageIdx = [0, 1, 2, 9, 5, 4, 3, 6, 7, 8];
    final activeVisual = pageIdx.indexOf(_tab).clamp(0, items.length - 1);

    final statusColor = sync.sessionExpired
        ? AppColors.bad
        : (sync.isSyncing ? AppColors.accent : (sync.isOnline && !sync.offlineDemo ? AppColors.ok : AppColors.warn));
    final statusText = sync.syncStatusLabel;
    final planBadge = sync.planBadgeText;

    Widget sidebarItem(int vis) {
      final it = items[vis];
      final target = pageIdx[vis];
      final selected = _tab == target;
      final badgeCount = target == 6 ? (_pending + _errors) : 0;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: selected ? AppColors.accent.withOpacity(isDark ? 0.16 : 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _go(target),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: selected ? Border.all(color: AppColors.accent.withOpacity(0.45)) : null,
              ),
              child: Row(
                children: [
                  Icon(selected ? it.$2 : it.$1, size: 19, color: selected ? AppColors.accent : (isDark ? Colors.white70 : Colors.black54)),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      it.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? (isDark ? Colors.white : Colors.black87) : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                  ),
                  if (badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: (_errors > 0 ? AppColors.bad : AppColors.warn).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: _errors > 0 ? AppColors.bad : AppColors.warn),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget buildSidebar() {
      final groupsSeen = <String>{};
      return Container(
        width: 232,
        decoration: BoxDecoration(
          color: surface,
          border: Border(right: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.18))),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  const AppLogo(size: 38, radius: 10),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sync.storeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                        Text(sync.fullName.isNotEmpty ? sync.fullName : sync.username, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Theme.of(context).textTheme.bodySmall?.color)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (planBadge.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.indigo.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.indigo.withOpacity(0.35)),
                  ),
                  child: Text(planBadge, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isDark ? const Color(0xFFC4B5FD) : AppColors.indigo)),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (var vis = 0; vis < items.length; vis++) ...[
                    if (groupsSeen.add(items[vis].$5))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 14, 4),
                        child: Text(
                          items[vis].$5,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: Theme.of(context).textTheme.bodySmall?.color?.withOpacity(0.75)),
                        ),
                      ),
                    sidebarItem(vis),
                  ],
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.all(10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? AppColors.field : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.25)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: AppColors.accent.withOpacity(0.2),
                    child: Text((sync.fullName.isNotEmpty ? sync.fullName : sync.username).characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent, fontSize: 13)),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sync.role, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        Text(statusText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: statusColor, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sync Now',
                    visualDensity: VisualDensity.compact,
                    onPressed: sync.isSyncing ? null : _manualSync,
                    icon: const Icon(Icons.sync, size: 18),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: desktop
          ? PreferredSize(
              preferredSize: const Size.fromHeight(56),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.18))),
                ),
                child: Row(
                  children: [
                    Text(items[activeVisual].$3, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Connect phone scanner',
                      icon: const Icon(Icons.qr_code_scanner, size: 20),
                      onPressed: () => ScanHost.show(context),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: sync.sessionExpired ? _showReconnectDialog : _manualSync,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: statusColor.withOpacity(0.14), borderRadius: BorderRadius.circular(99), border: Border.all(color: statusColor.withOpacity(0.4))),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (sync.isSyncing)
                              SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 2, color: statusColor))
                            else
                              Icon(sync.sessionExpired ? Icons.lock_reset : Icons.circle, size: sync.sessionExpired ? 13 : 8, color: statusColor),
                            const SizedBox(width: 6),
                            Text(statusText, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: statusColor)),
                          ],
                        ),
                      ),
                    ),
                    if (_pending > 0 || _errors > 0) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => _go(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(color: (_errors > 0 ? AppColors.bad : AppColors.warn).withOpacity(0.16), borderRadius: BorderRadius.circular(99)),
                          child: Text('${_pending + _errors} pending', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _errors > 0 ? AppColors.bad : AppColors.warn)),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: isDark ? 'Light Mode' : 'Dark Mode',
                      onPressed: () => AppColors.themeMode.value = isDark ? ThemeMode.light : ThemeMode.dark,
                      icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
                    ),
                    IconButton(
                      tooltip: 'Sync Now',
                      onPressed: sync.isSyncing ? null : _manualSync,
                      icon: const Icon(Icons.sync, size: 20),
                    ),
                  ],
                ),
              ),
            )
          : AppBar(
              backgroundColor: surface,
              surfaceTintColor: Colors.transparent,
              title: Row(
                children: [
                  const AppLogo(size: 30, radius: 9),
                  const SizedBox(width: 10),
                  Flexible(child: Text('${sync.storeName} • ${items[activeVisual].$4}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: Platform.isAndroid ? 'Use as scanner' : 'Connect phone scanner',
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () => Platform.isAndroid
                      ? Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PhoneScannerPage()))
                      : ScanHost.show(context),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: sync.sessionExpired ? _showReconnectDialog : _manualSync,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: statusColor.withOpacity(0.14), borderRadius: BorderRadius.circular(99), border: Border.all(color: statusColor.withOpacity(0.4))),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(sync.sessionExpired ? Icons.lock_reset : Icons.circle, size: sync.sessionExpired ? 13 : 8, color: statusColor),
                        const SizedBox(width: 5),
                        Text(statusText, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: statusColor)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                  onPressed: () => AppColors.themeMode.value = isDark ? ThemeMode.light : ThemeMode.dark,
                  icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                ),
                IconButton(tooltip: 'Sync Now', onPressed: sync.isSyncing ? null : _manualSync, icon: const Icon(Icons.sync)),
              ],
            ),
      drawer: (desktop || tablet)
          ? null
          : Drawer(
              backgroundColor: surface,
              child: SafeArea(
                child: Column(
                  children: [
                    ListTile(
                      leading: const AppLogo(size: 40, radius: 11),
                      title: Text(sync.storeName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${sync.fullName.isNotEmpty ? sync.fullName : sync.username}${planBadge.isNotEmpty ? ' • $planBadge' : ''}', style: const TextStyle(fontSize: 12)),
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView(
                        children: [
                          for (var vis = 0; vis < items.length; vis++)
                            ListTile(
                              selected: _tab == pageIdx[vis],
                              selectedTileColor: AppColors.accent.withOpacity(0.12),
                              leading: Icon(items[vis].$1, color: _tab == pageIdx[vis] ? AppColors.accent : null),
                              title: Text(items[vis].$3, style: TextStyle(fontWeight: _tab == pageIdx[vis] ? FontWeight.bold : FontWeight.normal)),
                              trailing: (pageIdx[vis] == 6 && (_pending + _errors) > 0) ? Badge(label: Text('${_pending + _errors}')) : null,
                              onTap: () {
                                Navigator.pop(context);
                                _go(pageIdx[vis]);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: Column(
        children: [
          if (sync.sessionExpired && !sync.offlineDemo)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: AppColors.bad.withOpacity(0.18),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.bad, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sync.lastSyncMessage?.isNotEmpty == true ? sync.lastSyncMessage! : 'Session expired — offline records are safe, sign in to sync.',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _showReconnectDialog,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                    child: const Text('Reconnect'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Row(
              children: [
                if (desktop)
                  buildSidebar()
                else if (tablet)
                  SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height - 60),
                      child: IntrinsicHeight(
                        child: NavigationRail(
                          minWidth: 78,
                          backgroundColor: surface,
                          selectedIndex: activeVisual,
                          onDestinationSelected: (vis) => _go(pageIdx[vis]),
                          labelType: NavigationRailLabelType.all,
                          destinations: [
                            for (var vis = 0; vis < items.length; vis++)
                              NavigationRailDestination(
                                icon: (pageIdx[vis] == 6 && (_pending + _errors) > 0) ? Badge(label: Text('${_pending + _errors}'), child: Icon(items[vis].$1)) : Icon(items[vis].$1),
                                selectedIcon: Icon(items[vis].$2),
                                label: Text(items[vis].$4, style: const TextStyle(fontSize: 11)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(child: pages[_tab]),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: (desktop || tablet)
          ? null
          : NavigationBar(
              backgroundColor: surface,
              selectedIndex: _tab <= 3 ? _tab : (_tab == 5 ? 4 : 0),
              onDestinationSelected: (i) => _go(i == 4 ? 5 : i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Home'),
                NavigationDestination(icon: Icon(Icons.point_of_sale_outlined), label: 'POS'),
                NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Bills'),
                NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Items'),
                NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), label: 'Udhar'),
              ],
            ),
    );
  }
}

/* ---------------- POS COUNTER ---------------- */
class _CartLine {
  final Map<String, dynamic> med;
  String unit;
  int qty;
  _CartLine({required this.med, required this.unit, required this.qty});

  int get ups => (med['units_per_strip'] as int?) ?? 1;
  int get spb => (med['strips_per_box'] as int?) ?? 1;
  int get baseQty => qty * (unit == 'box' ? ups * spb : (unit == 'strip' ? ups : 1));
  double get mrp => (med['mrp'] as num?)?.toDouble() ?? 0.0;
  double get lineTotal => (ups * spb) > 0 ? mrp * baseQty / (ups * spb) : 0.0;
  String get unitLabel => unit == 'unit' ? (med['base_unit'] ?? 'Unit').toString() : (unit == 'strip' ? 'Strip of $ups' : 'Box of ${ups * spb}');
}

class _HeldBill {
  final String label;
  final List<_CartLine> lines;
  _HeldBill({required this.label, required this.lines});
}

class PosScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const PosScreen({super.key, required this.onChanged});
  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _discCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _buyerCtrl = TextEditingController();
  final _money = NumberFormat('#,##0.00');
  List<Map<String, dynamic>> _meds = [];
  List<Map<String, dynamic>> _customers = [];
  final List<_CartLine> _cart = [];
  final List<_HeldBill> _held = [];
  int? _customerId;
  String _stockFilter = 'ALL';
  String _discType = 'rs';
  String _payment = 'CASH';
  bool _showCartMobile = false;

  @override
  void initState() {
    super.initState();
    SyncService.instance.dataVersion.addListener(_onRemoteChange);
    _load();
    ScanHost.onCode = _onPhoneScan;
  }

  void _onRemoteChange() {
    if (mounted) _load();
  }

  Future<String> _onPhoneScan(String raw) async {
    final code = cleanCode(raw);
    String norm(Object? v) => '${v ?? ''}'.replaceFirst(RegExp(r'^0+'), '');
    final all = await LocalDb.instance.getMedicines();
    final hits = all.where((m) => norm(m['gtin']).isNotEmpty && norm(m['gtin']) == norm(code));
    if (!mounted) return 'Open the counter on the PC';
    if (hits.isEmpty) return 'Not in stock list: $code';
    final med = hits.first;
    final blocked = _isQuarantined(med) || ((med['stock'] as int?) ?? 0) <= 0;
    _quickAdd(med);
    return blocked ? 'NOT added (recalled or out of stock): ${med['name']}' : 'Added: ${med['name']}';
  }

  @override
  void dispose() {
    SyncService.instance.dataVersion.removeListener(_onRemoteChange);
    if (ScanHost.onCode == _onPhoneScan) ScanHost.onCode = null;
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _discCtrl.dispose();
    _paidCtrl.dispose();
    _buyerCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await LocalDb.instance.getMedicines(query: _searchCtrl.text);
    final custs = await LocalDb.instance.getCustomers();
    if (mounted) {
      setState(() {
        _meds = rows;
        _customers = custs;
      });
      final pending = PatientsScreen.pending;
      PatientsScreen.pending = {};
      for (final m in rows.where((m) => pending.containsKey(m['id']))) {
        final stock = (m['stock'] as int?) ?? 0;
        final want = pending[m['id']]!;
        for (var n = 0; n < want && (n == 0 || n < stock); n++) {
          _quickAdd(m);
        }
        if (want > stock) showAppToast(context, '${m['name']}: only $stock in stock');
      }
    }
  }

  List<Map<String, dynamic>> get _filteredMeds => _meds.where((m) {
        final stock = (m['stock'] as int?) ?? 0;
        final reorder = (m['reorder_level'] as int?) ?? 0;
        if (_stockFilter == 'IN') return stock > 0;
        if (_stockFilter == 'LOW') return stock > 0 && reorder > 0 && stock <= reorder;
        if (_stockFilter == 'OUT') return stock <= 0;
        return true;
      }).toList();

  double get _subtotal => _cart.fold(0.0, (s, c) => s + c.lineTotal);
  double get _discount {
    final v = double.tryParse(_discCtrl.text) ?? 0.0;
    return _discType == 'pct' ? _subtotal * v.clamp(0, 100) / 100 : v.clamp(0, _subtotal);
  }

  double get _total => (_subtotal - _discount).clamp(0, double.infinity);
  double get _paid => double.tryParse(_paidCtrl.text) ?? 0.0;
  double get _change => (_paid - _total) > 0 ? (_paid - _total) : 0.0;

  void _cycleLastUnit() {
    if (_cart.isEmpty) return;
    final c = _cart.last;
    final order = <String>['unit'];
    if (c.ups > 1 && c.spb > 1) order.add('strip');
    if (c.ups * c.spb > 1) order.add('box');
    if (order.length <= 1) return;
    final next = order[(order.indexOf(c.unit) + 1) % order.length];
    setState(() => c.unit = next);
    showAppToast(context, '${c.med['name']}: switched to ${c.unitLabel}');
  }

  void _holdBill() {
    if (_cart.isEmpty) return;
    final t = DateFormat('hh:mm a').format(DateTime.now());
    setState(() {
      _held.add(_HeldBill(
        label: '$t • Rs. ${_money.format(_total)}',
        lines: _cart.map((c) => _CartLine(med: c.med, unit: c.unit, qty: c.qty)).toList(),
      ));
      _cart.clear();
      _discCtrl.clear();
      _paidCtrl.clear();
      _showCartMobile = false;
    });
    showAppToast(context, 'Bill held.');
  }

  void _resumeBill(int idx) {
    final h = _held.removeAt(idx);
    if (_cart.isNotEmpty) _holdBill();
    setState(() => _cart.addAll(h.lines));
  }

  Future<void> _quickAddCustomer() async {
    final n = TextEditingController();
    final p = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Customer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: n, decoration: const InputDecoration(labelText: 'Customer Name *')),
            const SizedBox(height: 8),
            TextField(controller: p, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (n.text.trim().isEmpty) return;
              final id = await LocalDb.instance.addCustomer(name: n.text, phone: p.text);
              await _load();
              setState(() {
                _customerId = id;
                _payment = 'UDHAR';
              });
              if (ctx.mounted) Navigator.pop(ctx);
              if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
                SyncService.instance.syncAll();
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  bool _isQuarantined(Map<String, dynamic> m) => (m['is_quarantined'] as int?) == 1;

  bool _isControlled(_CartLine c) {
    final m = c.med;
    return (m['is_schedule_b'] as int?) == 1 ||
        (m['is_schedule_d'] as int?) == 1 ||
        (m['is_schedule_e'] as int?) == 1 ||
        (m['needs_rx'] as int?) == 1;
  }

  String _schedLabel(Map<String, dynamic> m) {
    final tags = <String>[
      if ((m['is_schedule_b'] as int?) == 1) 'B',
      if ((m['is_schedule_d'] as int?) == 1) 'D',
      if ((m['is_schedule_e'] as int?) == 1) 'E',
      if ((m['needs_rx'] as int?) == 1 && (m['is_schedule_b'] as int?) != 1 && (m['is_schedule_d'] as int?) != 1 && (m['is_schedule_e'] as int?) != 1) 'Rx',
    ];
    return tags.join('/');
  }

  void _quickAdd(Map<String, dynamic> m) {
    if (_isQuarantined(m)) return showAppToast(context, 'BLOCKED: ${m['name']} is under recall quarantine!', isError: true);
    if (((m['stock'] as int?) ?? 0) <= 0) return showAppToast(context, 'Out of stock: ${m['name']}');
    setState(() {
      final idx = _cart.indexWhere((c) => c.med['id'] == m['id'] && c.unit == 'unit');
      if (idx >= 0) {
        _cart[idx].qty++;
      } else {
        _cart.add(_CartLine(med: m, unit: 'unit', qty: 1));
      }
    });
  }

  Future<void> _openPicker(Map<String, dynamic> m) async {
    if (_isQuarantined(m)) return showAppToast(context, 'BLOCKED: ${m['name']} is quarantined (${m['recall_ref']})!', isError: true);
    final stock = (m['stock'] as int?) ?? 0;
    if (stock <= 0) return showAppToast(context, 'Out of stock: ${m['name']}');
    final ups = (m['units_per_strip'] as int?) ?? 1;
    final spb = (m['strips_per_box'] as int?) ?? 1;
    final mrp = (m['mrp'] as num?)?.toDouble() ?? 0.0;
    var unit = 'unit';
    var qty = 1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final base = qty * (unit == 'box' ? ups * spb : (unit == 'strip' ? ups : 1));
          final line = (ups * spb) > 0 ? mrp * base / (ups * spb) : 0.0;
          final sched = _schedLabel(m);
          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    Text('Available: $stock ${m['base_unit']}', style: const TextStyle(fontSize: 11, color: AppColors.ok, fontWeight: FontWeight.bold)),
                    if (sched.isNotEmpty)
                      Text('Schedule $sched', style: const TextStyle(fontSize: 11, color: AppColors.warn, fontWeight: FontWeight.bold)),
                  ],
                ),
                Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.accent.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.accent.withOpacity(0.25))),
                  child: Text('Batch #${m['fefo_batch']} • Exp: ${m['fefo_expiry']}', style: const TextStyle(fontSize: 12)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(label: Text('${m['base_unit']}'), selected: unit == 'unit', onSelected: (_) => setD(() => unit = 'unit')),
                    if (ups > 1 && spb > 1) ChoiceChip(label: Text('Strip ($ups)'), selected: unit == 'strip', onSelected: (_) => setD(() => unit = 'strip')),
                    if (ups * spb > 1) ChoiceChip(label: Text('Box (${ups * spb})'), selected: unit == 'box', onSelected: (_) => setD(() => unit = 'box')),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    IconButton.filledTonal(onPressed: () => setD(() => qty = (qty - 1).clamp(1, 9999)), icon: const Icon(Icons.remove)),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('$qty', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                    IconButton.filledTonal(onPressed: () => setD(() => qty++), icon: const Icon(Icons.add)),
                    const Spacer(),
                    Text('Rs. ${_money.format(line)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.ok)),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  setState(() => _cart.add(_CartLine(med: m, unit: unit, qty: qty)));
                  Navigator.pop(ctx);
                },
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                child: const Text('Add to Cart', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<Map<String, dynamic>?> _promptControlledApproval(List<_CartLine> ctrlLines) async {
    final qps = await LocalDb.instance.getQualifiedPersons();
    final drCtrl = TextEditingController();
    final pmdcCtrl = TextEditingController();
    final patCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    int? qpId = qps.isNotEmpty ? (qps.first['id'] as int) : null;
    String? err;

    if (!mounted) return null;
    return showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Schedule B / D / E Register Entry'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.12), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warn.withOpacity(0.35))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final c in ctrlLines)
                          Text('• ${c.med['name']} ${c.med['strength']} (${c.qty}x ${c.unitLabel}) [${_schedLabel(c.med)}]', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  if (qps.isEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
                      child: const Text('No Qualified Person / Admin found. Add one in Settings → Staff & Approval PINs.', style: TextStyle(fontSize: 12, color: AppColors.bad)),
                    ),
                  ],
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: const TextStyle(color: AppColors.bad, fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: drCtrl, decoration: const InputDecoration(labelText: 'Doctor Name *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: pmdcCtrl, decoration: const InputDecoration(labelText: 'PMDC #'))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: patCtrl, decoration: const InputDecoration(labelText: 'Patient Name *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone / Address'))),
                  ]),
                  const SizedBox(height: 8),
                  if (qps.isNotEmpty)
                    DropdownButtonFormField<int>(
                      value: qpId,
                      decoration: const InputDecoration(labelText: 'Qualified Person'),
                      items: qps
                          .map((q) => DropdownMenuItem<int>(
                                value: q['id'] as int,
                                child: Text('${q['full_name']} (${q['role'] == 'ADMIN' ? 'Admin' : 'Pharmacist'})'),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => qpId = v),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(labelText: 'Approval PIN (4–6 digits)', counterText: ''),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (drCtrl.text.trim().isEmpty || patCtrl.text.trim().isEmpty) {
                  return setD(() => err = 'Doctor name and Patient name are required.');
                }
                final selQp = qps.where((q) => q['id'] == qpId).firstOrNull;
                final savedPin = (selQp?['pin'] ?? '').toString().trim();
                if (savedPin.isNotEmpty && pinCtrl.text.trim() != savedPin) {
                  return setD(() => err = 'Invalid Approval PIN for ${selQp?['full_name']}.');
                }
                Navigator.pop(ctx, {
                  'doctor_name': drCtrl.text.trim(),
                  'doctor_pmdc': pmdcCtrl.text.trim(),
                  'patient_name': patCtrl.text.trim(),
                  'patient_contact': phoneCtrl.text.trim(),
                  'qp_id': qpId,
                  'approved_by': (selQp?['full_name'] ?? SyncService.instance.fullName).toString(),
                  'pin': pinCtrl.text.trim(),
                });
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
              child: const Text('Approve & Complete Sale', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    if (_payment == 'UDHAR' && _customerId == null) {
      return showAppToast(context, 'Choose or add an Udhar customer first.', isError: true);
    }

    final ctrlLines = _cart.where(_isControlled).toList();
    Map<String, dynamic>? rxData;
    if (ctrlLines.isNotEmpty) {
      rxData = await _promptControlledApproval(ctrlLines);
      if (rxData == null) return; // cancelled
    }

    final cust = _customerId == null ? null : _customers.where((c) => c['id'] == _customerId).firstOrNull;
    final custName = cust?['name']?.toString() ?? 'Walk-in Customer';
    final uuid = const Uuid().v4();
    final invRef = 'LOC-${uuid.substring(0, 6).toUpperCase()}';
    final subtotal = _subtotal;
    final total = _total;
    final disc = _discount;
    final paid = _payment == 'UDHAR' ? _paid : (_paid > 0 ? _paid : total);
    final change = (paid - total) > 0 ? (paid - total) : 0.0;
    final buyerNtn = _buyerCtrl.text.trim();
    final payMethod = _payment;
    final nowStr = DateFormat('dd MMM yyyy hh:mm a').format(DateTime.now());

    final itemMaps = _cart
        .map((c) => {
              'medicine_id': c.med['id'],
              'name': '${c.med['name']} ${c.med['strength']}'.trim(),
              'unit': c.unit,
              'qty': c.qty,
              'base_qty': c.baseQty,
              'line_total': double.parse(c.lineTotal.toStringAsFixed(2)),
            })
        .toList();

    final linesSnapshot = _cart.map((c) => '${c.med['name']} | ${c.qty}x ${c.unitLabel} | Rs ${_money.format(c.lineTotal)}').toList();

    final payload = {
      'client_uuid': uuid,
      'expected_total': total.toStringAsFixed(2),
      'discount': disc.toStringAsFixed(2),
      'paid': paid.toStringAsFixed(2),
      'payment_method': payMethod,
      'customer_id': cust?['server_id']?.toString() ?? '',
      if (_customerId != null) 'local_customer_id': _customerId,
      'buyer_ntn_cnic': buyerNtn,
      if (rxData != null) ...{
        'qp_id': rxData['qp_id']?.toString() ?? '',
        'pin': rxData['pin'] ?? '',
        'prescription': {
          'prescriber_name': rxData['doctor_name'],
          'prescriber_reg_no': rxData['doctor_pmdc'],
          'patient_name': rxData['patient_name'],
          'patient_contact': rxData['patient_contact'],
        },
      },
      'items': itemMaps,
    };
    final summary = '${_cart.length} item(s) • Rs. ${_money.format(total)} ($payMethod)';

    await LocalDb.instance.queueSale(
      clientUuid: uuid,
      summary: summary,
      total: total,
      discount: disc,
      paymentMethod: payMethod,
      customerName: custName,
      buyerNtn: buyerNtn,
      payload: payload,
    );
    await LocalDb.instance.deductLocalStock(_cart.map((c) => {'medicine_id': c.med['id'], 'base_qty': c.baseQty}).toList());

    if (rxData != null) {
      for (final c in ctrlLines) {
        final curStock = (c.med['stock'] as int?) ?? 0;
        final after = (curStock - c.baseQty) < 0 ? 0 : (curStock - c.baseQty);
        await LocalDb.instance.logControlledEntry({
          'entry_type': 'SALE',
          'invoice_ref': invRef,
          'schedules': _schedLabel(c.med),
          'doctor_name': rxData['doctor_name'],
          'doctor_pmdc': rxData['doctor_pmdc'],
          'patient_name': rxData['patient_name'],
          'patient_contact': rxData['patient_contact'],
          'medicine_name': '${c.med['name']} ${c.med['strength']}'.trim(),
          'manufacturer': c.med['manufacturer'] ?? '',
          'batch_no': c.med['fefo_batch'] ?? '',
          'qty_label': '${c.qty}x ${c.unitLabel}',
          'balance_after': after,
          'approved_by': rxData['approved_by'],
        });
      }
    }

    if (payMethod == 'UDHAR' && _customerId != null) {
      await LocalDb.instance.addLedgerEntry(customerId: _customerId!, amount: total, note: 'POS Sale ($custName)');
    }

    final slip = StringBuffer()
      ..writeln(SyncService.instance.storeName)
      ..writeln(nowStr)
      ..writeln('Invoice: $invRef')
      ..writeln('Customer: $custName')
      ..writeln('Payment: $payMethod')
      ..writeln('----------------------------')
      ..writeln(linesSnapshot.join('\n'))
      ..writeln('----------------------------')
      ..writeln(disc > 0 ? 'Discount: Rs. ${_money.format(disc)}' : 'Subtotal: Rs. ${_money.format(subtotal)}')
      ..writeln('TOTAL: Rs. ${_money.format(total)}')
      ..writeln('Paid: Rs. ${_money.format(paid)} | Change: Rs. ${_money.format(change)}')
      ..writeln('Thank you!');

    setState(() {
      _cart.clear();
      _discCtrl.clear();
      _paidCtrl.clear();
      _buyerCtrl.clear();
      _customerId = null;
      _payment = 'CASH';
      _showCartMobile = false;
    });
    await _load();
    await widget.onChanged();

    if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
      SyncService.instance.syncAll().then((_) => widget.onChanged());
    }

    if (mounted) {
      Future<void> printHtml(String widthMm) async {
        final st = await LocalDb.instance.getStoreSettings();
        final path = await ExportUtil.printReceiptHtml(
          storeName: (st['store_name'] ?? SyncService.instance.storeName).toString(),
          address: (st['address'] ?? '').toString(),
          phone: (st['phone'] ?? '').toString(),
          footer: (st['receipt_footer'] ?? 'Thank you for visiting!').toString(),
          invoiceNo: invRef,
          dateStr: nowStr,
          customerName: custName,
          paymentMethod: payMethod,
          items: itemMaps,
          subtotal: subtotal,
          discount: disc,
          total: total,
          paid: paid,
          change: change,
          widthMm: widthMm,
        );
        if (mounted) showAppToast(context, 'Receipt saved ($widthMm mm): $path');
      }

      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.ok),
              SizedBox(width: 8),
              Text('Sale Complete'),
            ],
          ),
          content: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.black.withOpacity(0.18), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: SelectableText(slip.toString(), style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45)),
          ),
          actions: [
            TextButton.icon(
              onPressed: () => printHtml('58'),
              icon: const Icon(Icons.print_outlined, size: 16),
              label: const Text('58mm'),
            ),
            TextButton.icon(
              onPressed: () => printHtml('80'),
              icon: const Icon(Icons.print, size: 16),
              label: const Text('80mm'),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: slip.toString()));
                if (mounted) showAppToast(context, 'Receipt copied!');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('New Sale')),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 960;
    final meds = _filteredMeds;
    final surface = Theme.of(context).colorScheme.surface;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    final catalogPane = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  onChanged: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: Platform.isAndroid ? 'Search or scan medicine' : 'Search medicine, generic, rack or barcode… (F2)',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Platform.isAndroid
                        ? IconButton(
                            tooltip: 'Scan with camera',
                            icon: const Icon(Icons.qr_code_scanner),
                            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CameraScanPage(onCode: _onPhoneScan))),
                          )
                        : null,
                  ),
                ),
              ),
              if (wide) ...[
                const SizedBox(width: 8),
                Chip(
                  label: Text('F2 Search • F4 Hold • F8 Unit • F9 Pay', style: TextStyle(fontSize: 10.5, color: muted)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final f in const [('ALL', 'All'), ('IN', 'In Stock'), ('LOW', 'Low'), ('OUT', 'Out')])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(f.$2, style: const TextStyle(fontSize: 12)), selected: _stockFilter == f.$1, onSelected: (_) => setState(() => _stockFilter = f.$1)),
                ),
              for (var i = 0; i < _held.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    backgroundColor: const Color(0xFF4C1D95),
                    label: Text('Resume ${_held[i].label}', style: const TextStyle(fontSize: 11.5, color: Colors.white)),
                    onPressed: () => _resumeBill(i),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: meds.isEmpty
              ? const Center(child: Text('No items match.'))
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 84),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 215, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.88),
                  itemCount: meds.length,
                  itemBuilder: (_, i) {
                    final m = meds[i];
                    final stock = (m['stock'] as int?) ?? 0;
                    final reorder = (m['reorder_level'] as int?) ?? 0;
                    final ups = (m['units_per_strip'] as int?) ?? 1;
                    final spb = (m['strips_per_box'] as int?) ?? 1;
                    final mrp = (m['mrp'] as num?)?.toDouble() ?? 0.0;
                    final rack = (m['rack'] ?? '').toString();
                    final quar = _isQuarantined(m);
                    final sched = _schedLabel(m);
                    final unitPrice = (ups * spb) > 0 ? mrp / (ups * spb) : 0.0;
                    final pillColor = quar ? AppColors.bad : (stock <= 0 ? AppColors.bad : (reorder > 0 && stock <= reorder ? AppColors.warn : AppColors.ok));
                    final pillText = quar ? 'RECALL' : (stock <= 0 ? 'OUT' : (reorder > 0 && stock <= reorder ? 'LOW • $stock' : '$stock'));

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openPicker(m),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.card : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: quar ? AppColors.bad : (isDark ? AppColors.border : const Color(0xFFE2E8F0))),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 60,
                              width: double.infinity,
                              decoration: BoxDecoration(color: isDark ? AppColors.field : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                              child: Stack(
                                children: [
                                  Center(child: Icon(quar ? Icons.block : Icons.medication_outlined, color: quar ? AppColors.bad : AppColors.accent, size: 28)),
                                  if (rack.isNotEmpty)
                                    Positioned(top: 6, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.16), borderRadius: BorderRadius.circular(6)), child: Text(rack, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.warn)))),
                                  if (sched.isNotEmpty)
                                    Positioned(bottom: 5, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: AppColors.purple.withOpacity(0.22), borderRadius: BorderRadius.circular(6)), child: Text(sched, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.purple)))),
                                  Positioned(top: 6, right: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: pillColor.withOpacity(0.18), borderRadius: BorderRadius.circular(99)), child: Text(pillText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: pillColor)))),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text('${m['name']} ${m['strength']}'.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text((m['generic_name'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: muted)),
                            const Spacer(),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Rs. ${unitPrice.toStringAsFixed(2)}/${m['base_unit']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.accent)),
                                      Text('Rs. ${mrp.toStringAsFixed(0)}/box', style: TextStyle(fontSize: 10, color: muted)),
                                    ],
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _quickAdd(m),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [AppColors.accent, AppColors.indigo])),
                                    child: const Icon(Icons.add, size: 18, color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    final cartPane = Container(
      margin: wide ? const EdgeInsets.fromLTRB(0, 12, 12, 12) : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(wide ? 18 : 0),
        border: Border.all(color: isDark ? AppColors.border : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    value: _customerId,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Walk-in Customer')),
                      for (final c in _customers) DropdownMenuItem<int?>(value: c['id'] as int, child: Text(c['name'].toString(), overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() {
                      _customerId = v;
                      if (v != null && _payment == 'CASH') _payment = 'UDHAR';
                    }),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _quickAddCustomer,
                  icon: const Icon(Icons.person_add, size: 18),
                  style: IconButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                ),
                if (!wide) IconButton(onPressed: () => setState(() => _showCartMobile = false), icon: const Icon(Icons.close)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _cart.isEmpty
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_bag_outlined, size: 44, color: muted), const SizedBox(height: 8), Text('Your cart is empty', style: TextStyle(color: muted))]))
                : ListView.separated(
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = _cart[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child: Text('${c.med['name']} ${c.med['strength']}'.trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
                              Text('Rs. ${_money.format(c.lineTotal)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.ok)),
                            ]),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(c.unitLabel, style: TextStyle(fontSize: 11.5, color: muted)),
                                if (_isControlled(c)) ...[
                                  const SizedBox(width: 6),
                                  Text('[${_schedLabel(c.med)}]', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.warn)),
                                ],
                                const Spacer(),
                                IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => c.qty > 1 ? c.qty-- : _cart.removeAt(i)), icon: const Icon(Icons.remove_circle_outline, size: 19, color: AppColors.accent)),
                                Text('${c.qty}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => c.qty++), icon: const Icon(Icons.add_circle_outline, size: 19, color: AppColors.accent)),
                                IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _cart.removeAt(i)), icon: const Icon(Icons.close, size: 17, color: AppColors.bad)),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: isDark ? AppColors.border : const Color(0xFFE2E8F0)))),
            child: Column(
              children: [
                TextField(
                  controller: _buyerCtrl,
                  decoration: const InputDecoration(isDense: true, hintText: 'Buyer NTN / CNIC (optional FBR)', prefixIcon: Icon(Icons.badge_outlined, size: 18)),
                ),
                const SizedBox(height: 6),
                Row(children: [Text('Subtotal', style: TextStyle(color: muted, fontSize: 13)), const Spacer(), Text('Rs. ${_money.format(_subtotal)}', style: const TextStyle(fontWeight: FontWeight.bold))]),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('Discount', style: TextStyle(color: muted, fontSize: 13)),
                    const Spacer(),
                    TextButton(onPressed: () => setState(() => _discType = _discType == 'rs' ? 'pct' : 'rs'), child: Text(_discType == 'rs' ? 'Rs' : '%')),
                    SizedBox(width: 82, child: TextField(controller: _discCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, textAlign: TextAlign.right, decoration: const InputDecoration(isDense: true, hintText: '0'))),
                  ],
                ),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: AppColors.ok.withOpacity(0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.ok.withOpacity(0.35))),
                  child: Row(children: [const Text('Grand Total', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text('Rs. ${_money.format(_total)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.ok))]),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text('Paid', style: TextStyle(color: muted, fontSize: 13)),
                    const SizedBox(width: 8),
                    ActionChip(label: const Text('Exact', style: TextStyle(fontSize: 11, color: AppColors.accent)), onPressed: () => setState(() => _paidCtrl.text = _total.toStringAsFixed(2))),
                    const Spacer(),
                    SizedBox(width: 96, child: TextField(controller: _paidCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, textAlign: TextAlign.right, decoration: const InputDecoration(isDense: true, hintText: '0'))),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _payment,
                        decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9)),
                        items: const [
                          DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                          DropdownMenuItem(value: 'CARD', child: Text('Card')),
                          DropdownMenuItem(value: 'WALLET', child: Text('Wallet')),
                          DropdownMenuItem(value: 'UDHAR', child: Text('Udhar')),
                        ],
                        onChanged: (v) => setState(() => _payment = v ?? 'CASH'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('Chg: Rs. ${_money.format(_change)}', style: const TextStyle(fontSize: 12, color: AppColors.warn, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton.outlined(onPressed: _cart.isEmpty ? null : () => setState(() => _cart.clear()), icon: const Icon(Icons.delete_outline)),
                    const SizedBox(width: 6),
                    FilledButton.tonal(
                      onPressed: _cart.isEmpty ? null : _holdBill,
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7E22CE), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      child: const Text('Hold', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _cart.isEmpty ? null : _checkout,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Checkout (F9)', style: TextStyle(fontWeight: FontWeight.bold)),
                        style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320), padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final body = wide
        ? Row(children: [Expanded(child: catalogPane), SizedBox(width: 395, child: cartPane)])
        : Stack(
            children: [
              _showCartMobile ? cartPane : catalogPane,
              if (!_showCartMobile && _cart.isNotEmpty)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: FilledButton(
                    onPressed: () => setState(() => _showCartMobile = true),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320), padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    child: Row(children: [Text('${_cart.length} item(s) • Rs. ${_money.format(_total)}', style: const TextStyle(fontWeight: FontWeight.bold)), const Spacer(), const Text('View Cart →', style: TextStyle(fontWeight: FontWeight.bold))]),
                  ),
                ),
            ],
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): _holdBill,
        const SingleActivator(LogicalKeyboardKey.f8): _cycleLastUnit,
        const SingleActivator(LogicalKeyboardKey.f9): _checkout,
      },
      child: Focus(autofocus: true, child: body),
    );
  }
}

/* ---------------- SETTINGS ---------------- */
class SettingsScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const SettingsScreen({super.key, required this.onChanged});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _dlCtrl = TextEditingController();
  final _dlExpCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  final _maxDiscCtrl = TextEditingController();
  String _licType = 'FORM_9_PHARMACY';
  bool _reqScan = false;
  bool _refApprove = true;
  List<Map<String, dynamic>> _staff = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final st = await LocalDb.instance.getStoreSettings();
    final staff = await LocalDb.instance.getAllStaff();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (st['store_name'] ?? SyncService.instance.storeName).toString();
      _addrCtrl.text = (st['address'] ?? '').toString();
      _phoneCtrl.text = (st['phone'] ?? '').toString();
      _dlCtrl.text = (st['drug_license_no'] ?? '').toString();
      _dlExpCtrl.text = (st['license_expiry'] ?? '').toString();
      _footerCtrl.text = (st['receipt_footer'] ?? 'Thank you for visiting!').toString();
      _maxDiscCtrl.text = (st['max_discount'] ?? 10).toString();
      _licType = (st['license_type'] ?? 'FORM_9_PHARMACY').toString();
      _reqScan = (st['require_scan'] as int?) == 1;
      _refApprove = (st['refund_approval'] as int?) == 1;
      _staff = staff;
    });
  }

  Future<void> _saveStore() async {
    final data = {
      'store_name': _nameCtrl.text.trim().isEmpty ? 'PharmaPOS' : _nameCtrl.text.trim(),
      'address': _addrCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
      'drug_license_no': _dlCtrl.text.trim(),
      'license_expiry': _dlExpCtrl.text.trim(),
      'license_type': _licType,
      'receipt_footer': _footerCtrl.text.trim(),
      'max_discount': double.tryParse(_maxDiscCtrl.text) ?? 10,
      'require_scan': _reqScan ? 1 : 0,
      'refund_approval': _refApprove ? 1 : 0,
    };
    await LocalDb.instance.saveStoreSettings(data);
    SyncService.instance.updateLocalStoreName(data['store_name'].toString());
    if (!SyncService.instance.offlineDemo) {
      if (data['drug_license_no'].toString().isNotEmpty && data['license_expiry'].toString().isNotEmpty) {
        await SyncService.instance.queueMutation(
          endpoint: '/api/store',
          kind: 'STORE',
          summary: 'Update store profile: ${data['store_name']}',
          payload: data,
          syncNow: false,
        );
      }
      await SyncService.instance.queueMutation(
        endpoint: '/api/extras',
        kind: 'EXTRAS',
        summary: 'Update receipt footer & discount limit',
        payload: {
          'footer': data['receipt_footer'],
          'max_discount': (data['max_discount'] as double).round(),
        },
        syncNow: false,
      );
      await SyncService.instance.queueMutation(
        endpoint: '/api/scan-mode',
        kind: 'SETTING',
        summary: 'Require scan: ${_reqScan ? 'ON' : 'OFF'}',
        payload: {'on': _reqScan},
        syncNow: false,
      );
      await SyncService.instance.queueMutation(
        endpoint: '/api/refund-approval',
        kind: 'SETTING',
        summary: 'Refund PIN approval: ${_refApprove ? 'ON' : 'OFF'}',
        payload: {'on': _refApprove},
        syncNow: true,
      );
    }
    await widget.onChanged();
    if (mounted) showAppToast(context, 'Store settings saved & syncing to web!');
  }

  Future<void> _editStaff([Map<String, dynamic>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['full_name'] ?? '').toString());
    final userCtrl = TextEditingController(text: (existing?['username'] ?? '').toString());
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: (existing?['pin'] ?? '').toString());
    var role = (existing?['role'] ?? 'QUALIFIED_PERSON').toString();
    var active = existing == null ? true : ((existing['is_active'] as int?) == 1);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Staff / Qualified Person' : 'Edit Staff & Approval PIN'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name *')),
                const SizedBox(height: 8),
                TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'Username / Email (for Web Login)')),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: InputDecoration(labelText: existing == null ? 'Password (8+ chars for Web Login)' : 'New Password (leave blank to keep)'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const [
                    DropdownMenuItem(value: 'QUALIFIED_PERSON', child: Text('Qualified Person (Pharmacist)')),
                    DropdownMenuItem(value: 'ADMIN', child: Text('Admin / Owner')),
                    DropdownMenuItem(value: 'CASHIER', child: Text('Cashier')),
                  ],
                  onChanged: (v) => setD(() => role = v ?? 'QUALIFIED_PERSON'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'Approval PIN (4–6 digits)', helperText: 'Used for Schedule B/D/E dispensing', counterText: ''),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setD(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final existingId = existing?['id'] as int?;
                await LocalDb.instance.saveLocalStaff(
                  id: existingId,
                  username: userCtrl.text,
                  fullName: nameCtrl.text,
                  role: role,
                  pin: pinCtrl.text,
                  active: active,
                );
                if (!SyncService.instance.offlineDemo && userCtrl.text.trim().isNotEmpty) {
                  await SyncService.instance.queueMutation(
                    endpoint: '/api/users',
                    kind: 'STAFF',
                    summary: '${existing == null ? 'Add' : 'Edit'} staff: ${nameCtrl.text.trim()}',
                    payload: {
                      if (existingId != null && existingId > 0) 'id': existingId,
                      'username': userCtrl.text.trim(),
                      'full_name': nameCtrl.text.trim(),
                      'role': role,
                      'is_active': active,
                      if (passCtrl.text.isNotEmpty) 'password': passCtrl.text,
                      if (pinCtrl.text.trim().isNotEmpty) 'pin': pinCtrl.text.trim(),
                    },
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppToast(context, userCtrl.text.trim().isNotEmpty ? 'Staff saved & syncing to web.' : 'Staff saved locally.');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SyncService.instance;
    final isDark = AppColors.themeMode.value == ThemeMode.dark;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(leading: const AppLogo(size: 38, radius: 10), title: Text(s.storeName, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: const Text('Version $appVersion — tap to check for updates'), onTap: () => checkForUpdate(context, manual: true)),
              if (s.planBadgeText.isNotEmpty) ListTile(leading: const Icon(Icons.verified_outlined, color: AppColors.ok), title: const Text('Subscription Plan'), subtitle: Text(s.planBadgeText)),
              if (s.referralCode.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.card_giftcard_outlined, color: AppColors.ok),
                  title: const Text('Referral Code (+10 days each)'),
                  subtitle: Text(s.referralCode, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold, color: AppColors.ok)),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: s.referralCode));
                      if (context.mounted) showAppToast(context, 'Referral code copied!');
                    },
                  ),
                ),
              ListTile(leading: const Icon(Icons.person_outline), title: const Text('Signed in as'), subtitle: Text('${s.fullName.isNotEmpty ? s.fullName : s.username} (${s.role})')),
              ListTile(leading: const Icon(Icons.cloud_outlined), title: const Text('Server URL'), subtitle: Text(s.offlineDemo ? 'Offline Demo Mode (no server)' : s.serverUrl)),
              ListTile(leading: const Icon(Icons.schedule), title: const Text('Last Sync'), subtitle: Text('${s.lastSyncAt ?? 'Never'}${s.lastSyncMessage != null ? '\n${s.lastSyncMessage}' : ''}')),
              SwitchListTile(
                secondary: const Icon(Icons.sync_outlined, color: AppColors.accent),
                title: const Text('Auto Background Sync'),
                subtitle: const Text('Live change polling (6s) & instant push on save'),
                value: s.autoSync,
                onChanged: (v) async {
                  await s.setAutoSync(v);
                  if (mounted) setState(() {});
                },
              ),
              SwitchListTile(
                secondary: Icon(isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
                title: const Text('Dark Mode'),
                value: isDark,
                onChanged: (v) {
                  AppColors.themeMode.value = v ? ThemeMode.dark : ThemeMode.light;
                  setState(() {});
                },
              ),
              ListTile(
                leading: const Icon(Icons.wifi_find, color: AppColors.accent),
                title: const Text('Test Server Connection'),
                subtitle: const Text('Verify reachability, latency & login session'),
                onTap: () async {
                  final msg = await s.testConnection();
                  if (context.mounted) showAppToast(context, msg, isError: msg.contains('expired') || msg.contains('Cannot'));
                },
              ),
              ListTile(
                leading: const Icon(Icons.system_update_outlined, color: AppColors.ok),
                title: const Text('Check for App Updates'),
                subtitle: const Text('Checks latest published release on your server'),
                onTap: () async {
                  final info = await s.checkForUpdates(isWindows: Platform.isWindows);
                  if (!context.mounted) return;
                  if (info == null) return showAppToast(context, 'Could not check for updates.', isError: true);
                  final ver = info['versionName']?.toString() ?? 'none';
                  showAppToast(context, ver == 'none' ? 'You are up to date.' : 'Latest server version: $ver (available at /download)');
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Store Details & Drug License', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 10),
                TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Pharmacy / Store Name')),
                const SizedBox(height: 8),
                TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'Address')),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Phone'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _dlCtrl, decoration: const InputDecoration(labelText: 'Drug License #'))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: ['FORM_9_PHARMACY', 'FORM_10_MEDICAL_STORE'].contains(_licType) ? _licType : 'FORM_9_PHARMACY',
                      decoration: const InputDecoration(labelText: 'License Type'),
                      items: const [
                        DropdownMenuItem(value: 'FORM_9_PHARMACY', child: Text('Form 9 (Pharmacy)')),
                        DropdownMenuItem(value: 'FORM_10_MEDICAL_STORE', child: Text('Form 10 (Medical Store)')),
                      ],
                      onChanged: (v) => setState(() => _licType = v ?? 'FORM_9_PHARMACY'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _dlExpCtrl, decoration: const InputDecoration(labelText: 'License Expiry', hintText: 'YYYY-MM-DD'))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _maxDiscCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Discount %'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _footerCtrl, decoration: const InputDecoration(labelText: 'Receipt Footer'))),
                ]),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Require Barcode Scan'), value: _reqScan, onChanged: (v) => setState(() => _reqScan = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Require PIN for Refunds'), value: _refApprove, onChanged: (v) => setState(() => _refApprove = v)),
                const SizedBox(height: 6),
                FilledButton.icon(onPressed: _saveStore, icon: const Icon(Icons.save_outlined), label: const Text('Save Store Settings')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(child: Text('Staff & Qualified Person PINs', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                  FilledButton.icon(onPressed: () => _editStaff(), icon: const Icon(Icons.person_add, size: 16), label: const Text('Add')),
                ]),
                const SizedBox(height: 6),
                if (_staff.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('No local staff yet. Add a Qualified Person or Admin with a 4–6 digit PIN to approve controlled sales.'))
                else
                  for (final u in _staff)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(child: Text((u['full_name'] ?? 'U').toString().substring(0, 1).toUpperCase())),
                      title: Text(u['full_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${u['role']} • PIN: ${(u['pin'] ?? '').toString().isEmpty ? 'Not set' : '••••'}'),
                      trailing: IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _editStaff(u)),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () async {
            final json = await LocalDb.instance.exportFullBackupJson();
            final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
            final path = await ExportUtil.saveFile('pharmapos-backup-$stamp.json', json);
            if (context.mounted) showAppToast(context, 'JSON backup saved: $path');
          },
          icon: const Icon(Icons.backup_outlined),
          label: const Text('Export Full JSON Backup'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            await LocalDb.instance.seedDemoCatalog();
            await _load();
            await widget.onChanged();
            if (context.mounted) showAppToast(context, 'Sample demo catalog loaded into SQLite.');
          },
          icon: const Icon(Icons.dataset_outlined),
          label: const Text('Load Sample Demo Catalog'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            await LocalDb.instance.clearSyncedHistory();
            await widget.onChanged();
            if (context.mounted) showAppToast(context, 'Cleared synced history logs.');
          },
          icon: const Icon(Icons.cleaning_services_outlined),
          label: const Text('Clear Synced Queue Logs'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => s.logout(),
          icon: const Icon(Icons.logout, color: AppColors.bad),
          label: const Text('Sign Out', style: TextStyle(color: AppColors.bad)),
          style: OutlinedButton.styleFrom(side: BorderSide(color: AppColors.bad.withOpacity(0.5))),
        ),
      ],
    );
  }
}
