import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'db/local_db.dart';
import 'screens/accounts_screen.dart';
import 'screens/bills_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/receiving_screen.dart';
import 'screens/tools_screen.dart';
import 'services/sync_service.dart';
import 'theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalDb.instance.db;
  await SyncService.instance.init();
  runApp(const PharmaPosApp());
}

class PharmaPosApp extends StatelessWidget {
  const PharmaPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaPOS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.accent,
          secondary: AppColors.indigo,
          surface: AppColors.surface,
          error: AppColors.bad,
        ),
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
      ),
      home: const _RootGate(),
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
  }

  @override
  void dispose() {
    sync.removeListener(_onSync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => sync.isLoggedIn ? const HomeShell() : const LoginScreen();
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
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0.7, -0.8), radius: 1.4, colors: [Color(0xFF131B35), AppColors.bg]),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Container(
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 40, offset: const Offset(0, 18))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: const LinearGradient(colors: [AppColors.accent, AppColors.indigo])),
                          child: const Center(child: Text('P', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white))),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('PharmaPOS Native', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
                              Text('v2.0 • Full Offline SQLite Suite', style: TextStyle(fontSize: 12, color: Colors.white60)),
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
                    const SizedBox(height: 14),
                    const Divider(color: AppColors.border),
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

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  int _pending = 0;
  final sync = SyncService.instance;

  @override
  void initState() {
    super.initState();
    sync.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    sync.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final p = await LocalDb.instance.pendingCount();
    if (mounted) setState(() => _pending = p);
  }

  Future<void> _manualSync() async {
    final r = await sync.syncAll();
    await _refresh();
    if (!mounted) return;
    showAppToast(context, r.message);
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 960;
    final pages = [
      DashboardScreen(onNavigate: _go, onSync: _manualSync),
      PosScreen(onChanged: _refresh),
      BillsScreen(onChanged: _refresh),
      InventoryScreen(onChanged: _refresh),
      ReceivingScreen(onChanged: _refresh),
      AccountsScreen(onChanged: _refresh),
      ToolsScreen(onSync: _manualSync, onChanged: _refresh),
      SettingsScreen(onChanged: _refresh),
    ];
    final items = const [
      (Icons.dashboard_outlined, Icons.dashboard, 'Dashboard'),
      (Icons.point_of_sale_outlined, Icons.point_of_sale, 'POS'),
      (Icons.receipt_long_outlined, Icons.receipt_long, 'Bills'),
      (Icons.inventory_2_outlined, Icons.inventory_2, 'Items'),
      (Icons.download_outlined, Icons.download, 'Receive'),
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Accounts'),
      (Icons.sync_alt_outlined, Icons.sync_alt, 'Tools'),
      (Icons.settings_outlined, Icons.settings, 'Settings'),
    ];

    final statusColor = sync.isSyncing ? AppColors.accent : (sync.isOnline && !sync.offlineDemo ? AppColors.ok : AppColors.warn);
    final statusText = sync.isSyncing ? 'Syncing…' : (sync.offlineDemo ? 'Demo' : (sync.isOnline ? 'Online' : 'Offline'));
    final planBadge = sync.planBadgeText;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), gradient: const LinearGradient(colors: [AppColors.accent, AppColors.indigo])),
              child: Center(
                child: Text(sync.storeName.isNotEmpty ? sync.storeName[0].toUpperCase() : 'P', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(child: Text('${sync.storeName} • ${items[_tab].$3}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
            if (wide && planBadge.isNotEmpty) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: AppColors.indigo.withOpacity(0.18), borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.indigo.withOpacity(0.45))),
                child: Text(planBadge, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFC4B5FD))),
              ),
            ],
          ],
        ),
        actions: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: statusColor.withOpacity(0.14), borderRadius: BorderRadius.circular(99), border: Border.all(color: statusColor.withOpacity(0.4))),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 8, color: statusColor),
                const SizedBox(width: 6),
                Text(statusText, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: statusColor)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (_pending > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.15), borderRadius: BorderRadius.circular(99)),
              child: Text('$_pending', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.warn)),
            ),
          IconButton(tooltip: 'Sync Now', onPressed: sync.isSyncing ? null : _manualSync, icon: const Icon(Icons.sync)),
          const SizedBox(width: 4),
        ],
      ),
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: AppColors.surface,
              child: SafeArea(
                child: Column(
                  children: [
                    ListTile(
                      leading: CircleAvatar(backgroundColor: AppColors.indigo, child: Text(sync.storeName.isNotEmpty ? sync.storeName[0].toUpperCase() : 'P')),
                      title: Text(sync.storeName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${sync.fullName.isNotEmpty ? sync.fullName : sync.username}${planBadge.isNotEmpty ? ' • $planBadge' : ''}', style: const TextStyle(fontSize: 12)),
                    ),
                    const Divider(color: AppColors.border),
                    Expanded(
                      child: ListView(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            ListTile(
                              selected: _tab == i,
                              selectedTileColor: AppColors.accent.withOpacity(0.12),
                              leading: Icon(items[i].$1, color: _tab == i ? AppColors.accent : Colors.white70),
                              title: Text(items[i].$3, style: TextStyle(fontWeight: _tab == i ? FontWeight.bold : FontWeight.normal)),
                              trailing: (i == 6 && _pending > 0) ? Badge(label: Text('$_pending')) : null,
                              onTap: () {
                                Navigator.pop(context);
                                _go(i);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: Row(
        children: [
          if (wide)
            SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height - 56),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    backgroundColor: AppColors.surface,
                    selectedIndex: _tab,
                    onDestinationSelected: _go,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (var i = 0; i < items.length; i++)
                        NavigationRailDestination(
                          icon: (i == 6 && _pending > 0) ? Badge(label: Text('$_pending'), child: Icon(items[i].$1)) : Icon(items[i].$1),
                          selectedIcon: Icon(items[i].$2),
                          label: Text(items[i].$3, style: const TextStyle(fontSize: 11)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: pages[_tab]),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.surface,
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
    _load();
  }

  Future<void> _load() async {
    final rows = await LocalDb.instance.getMedicines(query: _searchCtrl.text);
    final custs = await LocalDb.instance.getCustomers();
    if (mounted) {
      setState(() {
        _meds = rows;
        _customers = custs;
      });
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
        backgroundColor: AppColors.surface,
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
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _quickAdd(Map<String, dynamic> m) {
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
          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.border)),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Available: $stock ${m['base_unit']}', style: const TextStyle(fontSize: 11, color: AppColors.ok, fontWeight: FontWeight.bold)),
                Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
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

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    if (_payment == 'UDHAR' && _customerId == null) {
      return showAppToast(context, 'Choose or add an Udhar customer first.');
    }

    final cust = _customerId == null ? null : _customers.where((c) => c['id'] == _customerId).firstOrNull;
    final custName = cust?['name']?.toString() ?? 'Walk-in Customer';
    final uuid = const Uuid().v4();
    final total = _total;
    final disc = _discount;
    final paid = _paid > 0 ? _paid : total;
    final linesSnapshot = _cart.map((c) => '${c.med['name']} | ${c.qty}x ${c.unitLabel} | Rs ${_money.format(c.lineTotal)}').toList();

    final payload = {
      'client_uuid': uuid,
      'expected_total': total.toStringAsFixed(2),
      'discount': disc.toStringAsFixed(2),
      'paid': paid.toStringAsFixed(2),
      'payment_method': _payment,
      'customer_id': cust?['server_id']?.toString() ?? '',
      'buyer_ntn_cnic': _buyerCtrl.text.trim(),
      'items': _cart
          .map((c) => {
                'medicine_id': c.med['id'],
                'name': '${c.med['name']} ${c.med['strength']}'.trim(),
                'unit': c.unit,
                'qty': c.qty,
                'base_qty': c.baseQty,
              })
          .toList(),
    };
    final summary = '${_cart.length} item(s) • Rs. ${_money.format(total)} ($_payment)';

    await LocalDb.instance.queueSale(
      clientUuid: uuid,
      summary: summary,
      total: total,
      discount: disc,
      paymentMethod: _payment,
      customerName: custName,
      payload: payload,
    );
    await LocalDb.instance.deductLocalStock(_cart.map((c) => {'medicine_id': c.med['id'], 'base_qty': c.baseQty}).toList());

    if (_payment == 'UDHAR' && _customerId != null) {
      await LocalDb.instance.addLedgerEntry(customerId: _customerId!, amount: total, note: 'POS Sale ($custName)');
    }

    final slip = StringBuffer()
      ..writeln(SyncService.instance.storeName)
      ..writeln(DateFormat('dd MMM yyyy hh:mm a').format(DateTime.now()))
      ..writeln('Customer: $custName')
      ..writeln('Payment: $_payment')
      ..writeln('----------------------------')
      ..writeln(linesSnapshot.join('\n'))
      ..writeln('----------------------------')
      ..writeln(disc > 0 ? 'Discount: Rs. ${_money.format(disc)}' : 'Subtotal: Rs. ${_money.format(_subtotal)}')
      ..writeln('TOTAL: Rs. ${_money.format(total)}')
      ..writeln('Paid: Rs. ${_money.format(paid)} | Change: Rs. ${_money.format(_change)}')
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

    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
      SyncService.instance.syncAll().then((_) => widget.onChanged());
    }

    if (mounted) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.ok),
              SizedBox(width: 8),
              Text('Sale Complete'),
            ],
          ),
          content: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: SelectableText(slip.toString(), style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45)),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: slip.toString()));
                if (mounted) showAppToast(context, 'Receipt copied!');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy Slip'),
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

    final catalogPane = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => _load(),
            decoration: const InputDecoration(hintText: 'Search medicine, generic, rack or barcode…', prefixIcon: Icon(Icons.search)),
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
                    final unitPrice = (ups * spb) > 0 ? mrp / (ups * spb) : 0.0;
                    final pillColor = stock <= 0 ? AppColors.bad : (reorder > 0 && stock <= reorder ? AppColors.warn : AppColors.ok);
                    final pillText = stock <= 0 ? 'OUT' : (reorder > 0 && stock <= reorder ? 'LOW • $stock' : '$stock');

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openPicker(m),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 60,
                              width: double.infinity,
                              decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12)),
                              child: Stack(
                                children: [
                                  const Center(child: Icon(Icons.medication_outlined, color: AppColors.accent, size: 28)),
                                  if (rack.isNotEmpty)
                                    Positioned(top: 6, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.16), borderRadius: BorderRadius.circular(6)), child: Text(rack, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.warn)))),
                                  Positioned(top: 6, right: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: pillColor.withOpacity(0.18), borderRadius: BorderRadius.circular(99)), child: Text(pillText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: pillColor)))),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text('${m['name']} ${m['strength']}'.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text((m['generic_name'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white60)),
                            const Spacer(),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Rs. ${unitPrice.toStringAsFixed(2)}/${m['base_unit']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.accent)),
                                      Text('Rs. ${mrp.toStringAsFixed(0)}/box', style: const TextStyle(fontSize: 10, color: Colors.white54)),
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
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(wide ? 18 : 0), border: Border.all(color: AppColors.border)),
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
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: _cart.isEmpty
                ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_bag_outlined, size: 44, color: Colors.white24), SizedBox(height: 8), Text('Your cart is empty', style: TextStyle(color: Colors.white60))]))
                : ListView.separated(
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                    itemBuilder: (_, i) {
                      final c = _cart[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [Expanded(child: Text('${c.med['name']} ${c.med['strength']}'.trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold))), Text('Rs. ${_money.format(c.lineTotal)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.ok))]),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(c.unitLabel, style: const TextStyle(fontSize: 11.5, color: Colors.white60)),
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
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
            child: Column(
              children: [
                Row(children: [const Text('Subtotal', style: TextStyle(color: Colors.white60, fontSize: 13)), const Spacer(), Text('Rs. ${_money.format(_subtotal)}', style: const TextStyle(fontWeight: FontWeight.bold))]),
                const SizedBox(height: 5),
                Row(
                  children: [
                    const Text('Discount', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const Spacer(),
                    TextButton(onPressed: () => setState(() => _discType = _discType == 'rs' ? 'pct' : 'rs'), child: Text(_discType == 'rs' ? 'Rs' : '%')),
                    SizedBox(width: 82, child: TextField(controller: _discCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, textAlign: TextAlign.right, decoration: const InputDecoration(isDense: true, hintText: '0'))),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: AppColors.ok.withOpacity(0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.ok.withOpacity(0.35))),
                  child: Row(children: [const Text('Grand Total', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text('Rs. ${_money.format(_total)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.ok))]),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Paid', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const SizedBox(width: 8),
                    ActionChip(label: const Text('Exact', style: TextStyle(fontSize: 11, color: AppColors.accent)), onPressed: () => setState(() => _paidCtrl.text = _total.toStringAsFixed(2))),
                    const Spacer(),
                    SizedBox(width: 96, child: TextField(controller: _paidCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, textAlign: TextAlign.right, decoration: const InputDecoration(isDense: true, hintText: '0'))),
                  ],
                ),
                const SizedBox(height: 6),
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
                        label: const Text('Checkout', style: TextStyle(fontWeight: FontWeight.bold)),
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

    if (wide) {
      return Row(children: [Expanded(child: catalogPane), SizedBox(width: 395, child: cartPane)]);
    }
    return Stack(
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
  }
}

/* ---------------- SETTINGS ---------------- */
class SettingsScreen extends StatelessWidget {
  final Future<void> Function() onChanged;
  const SettingsScreen({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = SyncService.instance;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(leading: const Icon(Icons.storefront_outlined, color: AppColors.accent), title: const Text('Pharmacy'), subtitle: Text(s.storeName)),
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
              ListTile(leading: const Icon(Icons.person_outline), title: const Text('Signed in as'), subtitle: Text('${s.fullName.isNotEmpty ? s.fullName : s.username} (${s.username})')),
              ListTile(leading: const Icon(Icons.cloud_outlined), title: const Text('Server URL'), subtitle: Text(s.offlineDemo ? 'Offline Demo Mode (no server)' : s.serverUrl)),
              ListTile(leading: const Icon(Icons.schedule), title: const Text('Last Sync'), subtitle: Text(s.lastSyncAt ?? 'Never')),
              const ListTile(leading: Icon(Icons.info_outline), title: Text('App Version'), subtitle: Text('PharmaPOS Native v2.0.0 — Full Offline Suite')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () async {
            await LocalDb.instance.seedDemoCatalog();
            await onChanged();
            if (context.mounted) showAppToast(context, 'Sample demo catalog loaded into SQLite.');
          },
          icon: const Icon(Icons.dataset_outlined),
          label: const Text('Load Sample Demo Catalog'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            await LocalDb.instance.clearSyncedHistory();
            await onChanged();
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
