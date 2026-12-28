import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'db/local_db.dart';
import 'services/sync_service.dart';

const _bg = Color(0xFF090E1A);
const _surface = Color(0xFF0F1628);
const _card = Color(0xFF131C31);
const _field = Color(0xFF17223A);
const _border = Color(0xFF22304C);
const _accent = Color(0xFF38BDF8);
const _indigo = Color(0xFF6366F1);
const _ok = Color(0xFF34D399);
const _warn = Color(0xFFFBBF24);
const _bad = Color(0xFFF87171);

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
        scaffoldBackgroundColor: _bg,
        colorScheme: const ColorScheme.dark(
          primary: _accent,
          secondary: _indigo,
          surface: _surface,
          error: _bad,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: _field,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _accent, width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        cardTheme: CardThemeData(
          color: _card,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: _border),
          ),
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
  Widget build(BuildContext context) {
    return sync.isLoggedIn ? const HomeShell() : const LoginScreen();
  }
}

/* ---------------- LOGIN / SERVER SETUP ---------------- */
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
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: _border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(colors: [_accent, _indigo]),
                        ),
                        child: const Center(
                          child: Text('P', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PharmaPOS Native', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                            Text('100% Offline SQLite • Auto Cloud Sync', style: TextStyle(fontSize: 12, color: Colors.white60)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _bad.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _bad.withOpacity(0.4)),
                      ),
                      child: Text(_error!, style: const TextStyle(color: _bad, fontSize: 13)),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Server URL',
                      hintText: 'https://yoursite.com/index.php',
                      prefixIcon: Icon(Icons.cloud_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _userCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Username or Email',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passCtrl,
                    obscureText: _hidePass,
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
                      backgroundColor: _accent,
                      foregroundColor: const Color(0xFF041320),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(_busy ? 'Connecting…' : 'Sign In & Sync', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  const SizedBox(height: 12),
                  const Divider(color: _border),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => SyncService.instance.startOfflineDemo(),
                    icon: const Icon(Icons.offline_bolt_outlined, color: _ok),
                    label: const Text('Try Offline Demo Mode (SQLite)', style: TextStyle(color: _ok)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: _ok.withOpacity(0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.message), backgroundColor: _surface),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 900;
    final titles = ['POS Counter', 'Sync Queue', 'Catalog', 'Cold-Chain', 'Settings'];
    final pages = [
      PosScreen(onChanged: _refresh),
      SyncQueueScreen(onSync: _manualSync, onChanged: _refresh),
      const CatalogScreen(),
      ColdChainScreen(onChanged: _refresh),
      SettingsScreen(onChanged: _refresh),
    ];

    final statusColor = sync.isSyncing ? _accent : (sync.isOnline && !sync.offlineDemo ? _ok : _warn);
    final statusText = sync.isSyncing
        ? 'Syncing…'
        : (sync.offlineDemo ? 'Offline Demo' : (sync.isOnline ? 'Online' : 'Offline'));

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _surface,
        surfaceTintColor: Colors.transparent,
        title: Text(titles[_tab], style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: statusColor.withOpacity(0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 8, color: statusColor),
                const SizedBox(width: 6),
                Text(statusText, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: statusColor)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (_pending > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _warn.withOpacity(0.15),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('$_pending pending', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _warn)),
            ),
          IconButton(
            tooltip: 'Sync Now',
            onPressed: sync.isSyncing ? null : _manualSync,
            icon: const Icon(Icons.sync),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Row(
        children: [
          if (wide)
            NavigationRail(
              backgroundColor: _surface,
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(icon: Icon(Icons.point_of_sale_outlined), selectedIcon: Icon(Icons.point_of_sale), label: Text('POS')),
                NavigationRailDestination(icon: Icon(Icons.sync_alt_outlined), selectedIcon: Icon(Icons.sync_alt), label: Text('Sync')),
                NavigationRailDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2), label: Text('Catalog')),
                NavigationRailDestination(icon: Icon(Icons.thermostat_outlined), selectedIcon: Icon(Icons.thermostat), label: Text('Cold')),
                NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: Text('Settings')),
              ],
            ),
          Expanded(child: pages[_tab]),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              backgroundColor: _surface,
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.point_of_sale_outlined), label: 'POS'),
                NavigationDestination(icon: Icon(Icons.sync_alt_outlined), label: 'Sync'),
                NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Catalog'),
                NavigationDestination(icon: Icon(Icons.thermostat_outlined), label: 'Cold'),
                NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
              ],
            ),
    );
  }
}

/* ---------------- POS COUNTER ---------------- */
class _CartLine {
  final Map<String, dynamic> med;
  String unit; // unit | strip | box
  int qty;
  _CartLine({required this.med, required this.unit, required this.qty});

  int get ups => (med['units_per_strip'] as int?) ?? 1;
  int get spb => (med['strips_per_box'] as int?) ?? 1;
  int get baseQty => qty * (unit == 'box' ? ups * spb : (unit == 'strip' ? ups : 1));
  double get mrp => (med['mrp'] as num?)?.toDouble() ?? 0.0;
  double get lineTotal => (ups * spb) > 0 ? mrp * baseQty / (ups * spb) : 0.0;
  String get unitLabel => unit == 'unit'
      ? (med['base_unit'] ?? 'Unit').toString()
      : (unit == 'strip' ? 'Strip of $ups' : 'Box of ${ups * spb}');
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
  final _money = NumberFormat('#,##0.00');
  List<Map<String, dynamic>> _meds = [];
  final List<_CartLine> _cart = [];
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
    if (mounted) setState(() => _meds = rows);
  }

  double get _subtotal => _cart.fold(0.0, (s, c) => s + c.lineTotal);
  double get _discount {
    final v = double.tryParse(_discCtrl.text) ?? 0.0;
    if (_discType == 'pct') return _subtotal * v.clamp(0, 100) / 100;
    return v.clamp(0, _subtotal);
  }

  double get _total => (_subtotal - _discount).clamp(0, double.infinity);
  double get _paid => double.tryParse(_paidCtrl.text) ?? 0.0;
  double get _change => (_paid - _total) > 0 ? (_paid - _total) : 0.0;

  void _quickAdd(Map<String, dynamic> m) {
    final stock = (m['stock'] as int?) ?? 0;
    if (stock <= 0) {
      _toast('Out of stock: ${m['name']}');
      return;
    }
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
    if (stock <= 0) {
      _toast('Out of stock: ${m['name']}');
      return;
    }
    final ups = (m['units_per_strip'] as int?) ?? 1;
    final spb = (m['strips_per_box'] as int?) ?? 1;
    final mrp = (m['mrp'] as num?)?.toDouble() ?? 0.0;
    String unit = 'unit';
    int qty = 1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final base = qty * (unit == 'box' ? ups * spb : (unit == 'strip' ? ups : 1));
          final line = (ups * spb) > 0 ? mrp * base / (ups * spb) : 0.0;
          return AlertDialog(
            backgroundColor: _surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: _border)),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Available: $stock ${m['base_unit']}', style: const TextStyle(fontSize: 11, color: _ok, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: _field, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
                  child: Text('Batch #${m['fefo_batch']} • Exp: ${m['fefo_expiry']}', style: const TextStyle(fontSize: 12)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('${m['base_unit']}'),
                      selected: unit == 'unit',
                      onSelected: (_) => setD(() => unit = 'unit'),
                    ),
                    if (ups > 1 && spb > 1)
                      ChoiceChip(
                        label: Text('Strip ($ups)'),
                        selected: unit == 'strip',
                        onSelected: (_) => setD(() => unit = 'strip'),
                      ),
                    if (ups * spb > 1)
                      ChoiceChip(
                        label: Text('Box (${ups * spb})'),
                        selected: unit == 'box',
                        onSelected: (_) => setD(() => unit = 'box'),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    IconButton.filledTonal(onPressed: () => setD(() => qty = (qty - 1).clamp(1, 9999)), icon: const Icon(Icons.remove)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text('$qty', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                    IconButton.filledTonal(onPressed: () => setD(() => qty++), icon: const Icon(Icons.add)),
                    const Spacer(),
                    Text('Rs. ${_money.format(line)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _ok)),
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
                style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF041320)),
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
    final uuid = const Uuid().v4();
    final total = _total;
    final payload = {
      'client_uuid': uuid,
      'expected_total': total.toStringAsFixed(2),
      'discount': _discount.toStringAsFixed(2),
      'paid': (_paid > 0 ? _paid : total).toStringAsFixed(2),
      'payment_method': _payment,
      'customer_id': '',
      'buyer_ntn_cnic': '',
      'items': _cart
          .map((c) => {
                'medicine_id': c.med['id'],
                'unit': c.unit,
                'qty': c.qty,
                'base_qty': c.baseQty,
              })
          .toList(),
    };
    final summary = '${_cart.length} item(s) • Rs. ${_money.format(total)} ($_payment)';

    await LocalDb.instance.queueSale(clientUuid: uuid, summary: summary, total: total, payload: payload);
    await LocalDb.instance.deductLocalStock(
      _cart.map((c) => {'medicine_id': c.med['id'], 'base_qty': c.baseQty}).toList(),
    );

    setState(() {
      _cart.clear();
      _discCtrl.clear();
      _paidCtrl.clear();
      _showCartMobile = false;
    });
    await _load();
    await widget.onChanged();

    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
      final res = await SyncService.instance.syncAll();
      await widget.onChanged();
      _toast('Sale saved offline & ${res.message}');
    } else {
      _toast('Sale saved offline to SQLite! Will auto-sync when online.');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: _surface));
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 900;
    final catalogPane = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => _load(),
            decoration: const InputDecoration(
              hintText: 'Search medicine, generic name, rack or barcode…',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: _meds.isEmpty
              ? const Center(child: Text('No items cached yet. Sign in & sync or load Demo Catalog in Settings.', textAlign: TextAlign.center))
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.92,
                  ),
                  itemCount: _meds.length,
                  itemBuilder: (_, i) {
                    final m = _meds[i];
                    final stock = (m['stock'] as int?) ?? 0;
                    final reorder = (m['reorder_level'] as int?) ?? 0;
                    final ups = (m['units_per_strip'] as int?) ?? 1;
                    final spb = (m['strips_per_box'] as int?) ?? 1;
                    final mrp = (m['mrp'] as num?)?.toDouble() ?? 0.0;
                    final unitPrice = (ups * spb) > 0 ? mrp / (ups * spb) : 0.0;
                    final pillColor = stock <= 0 ? _bad : (reorder > 0 && stock <= reorder ? _warn : _ok);
                    final pillText = stock <= 0 ? 'OUT' : (reorder > 0 && stock <= reorder ? 'LOW • $stock' : '$stock');

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openPicker(m),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _card,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 60,
                              width: double.infinity,
                              decoration: BoxDecoration(color: _field, borderRadius: BorderRadius.circular(12)),
                              child: Stack(
                                children: [
                                  const Center(child: Icon(Icons.medication_outlined, color: _accent, size: 28)),
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(color: pillColor.withOpacity(0.18), borderRadius: BorderRadius.circular(99)),
                                      child: Text(pillText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: pillColor)),
                                    ),
                                  ),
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
                                      Text('Rs. ${unitPrice.toStringAsFixed(2)}/${m['base_unit']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _accent)),
                                      Text('Rs. ${mrp.toStringAsFixed(0)}/box', style: const TextStyle(fontSize: 10, color: Colors.white54)),
                                    ],
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _quickAdd(m),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      gradient: const LinearGradient(colors: [_accent, _indigo]),
                                    ),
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
        color: _surface,
        borderRadius: BorderRadius.circular(wide ? 18 : 0),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Text('Cart Items', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: _field, borderRadius: BorderRadius.circular(99)),
                  child: Text('${_cart.length} items', style: const TextStyle(fontSize: 11, color: _accent)),
                ),
                const Spacer(),
                if (!wide) TextButton(onPressed: () => setState(() => _showCartMobile = false), child: const Text('Catalog')),
              ],
            ),
          ),
          const Divider(height: 1, color: _border),
          Expanded(
            child: _cart.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shopping_bag_outlined, size: 44, color: Colors.white24),
                        SizedBox(height: 8),
                        Text('Your cart is empty', style: TextStyle(color: Colors.white60)),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: _border),
                    itemBuilder: (_, i) {
                      final c = _cart[i];
                      return ListTile(
                        title: Text('${c.med['name']} ${c.med['strength']}'.trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        subtitle: Text('${c.qty} × ${c.unitLabel}', style: const TextStyle(fontSize: 12, color: Colors.white60)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Rs. ${_money.format(c.lineTotal)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            IconButton(
                              icon: const Icon(Icons.close, size: 16, color: _bad),
                              onPressed: () => setState(() => _cart.removeAt(i)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: _border))),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('Subtotal', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const Spacer(),
                    Text('Rs. ${_money.format(_subtotal)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Discount', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setState(() => _discType = _discType == 'rs' ? 'pct' : 'rs'),
                      child: Text(_discType == 'rs' ? 'Rs' : '%'),
                    ),
                    SizedBox(
                      width: 82,
                      child: TextField(
                        controller: _discCtrl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.right,
                        decoration: const InputDecoration(isDense: true, hintText: '0'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _ok.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _ok.withOpacity(0.35)),
                  ),
                  child: Row(
                    children: [
                      const Text('Grand Total', style: TextStyle(fontWeight: FontWeight.bold)),
                      const Spacer(),
                      Text('Rs. ${_money.format(_total)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _ok)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Paid', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const SizedBox(width: 8),
                    ActionChip(
                      label: const Text('Exact', style: TextStyle(fontSize: 11, color: _accent)),
                      onPressed: () => setState(() => _paidCtrl.text = _total.toStringAsFixed(2)),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 100,
                      child: TextField(
                        controller: _paidCtrl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.right,
                        decoration: const InputDecoration(isDense: true, hintText: '0'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _payment,
                        decoration: const InputDecoration(isDense: true),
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
                    Text('Change: Rs. ${_money.format(_change)}', style: const TextStyle(fontSize: 12, color: _warn, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton.outlined(
                      onPressed: _cart.isEmpty ? null : () => setState(() => _cart.clear()),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _cart.isEmpty ? null : _checkout,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Complete Sale', style: TextStyle(fontWeight: FontWeight.bold)),
                        style: FilledButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: const Color(0xFF041320),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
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
      return Row(
        children: [
          Expanded(child: catalogPane),
          SizedBox(width: 390, child: cartPane),
        ],
      );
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
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: const Color(0xFF041320),
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Row(
                children: [
                  Text('${_cart.length} item(s) • Rs. ${_money.format(_total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  const Text('View Cart →', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/* ---------------- SYNC QUEUE ---------------- */
class SyncQueueScreen extends StatefulWidget {
  final Future<void> Function() onSync;
  final Future<void> Function() onChanged;
  const SyncQueueScreen({super.key, required this.onSync, required this.onChanged});
  @override
  State<SyncQueueScreen> createState() => _SyncQueueScreenState();
}

class _SyncQueueScreenState extends State<SyncQueueScreen> {
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await LocalDb.instance.getQueue();
    if (mounted) setState(() => _rows = r);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Expanded(child: Text('Offline Sales & Sync Queue', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
              TextButton.icon(
                onPressed: () async {
                  await LocalDb.instance.retryErrors();
                  await widget.onSync();
                  await _load();
                },
                icon: const Icon(Icons.replay),
                label: const Text('Retry Errors'),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: () async {
                  await widget.onSync();
                  await _load();
                },
                icon: const Icon(Icons.sync),
                label: const Text('Sync Now'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _rows.isEmpty
              ? const Center(child: Text('No offline sales yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _rows.length,
                  itemBuilder: (_, i) {
                    final r = _rows[i];
                    final st = (r['status'] ?? '').toString();
                    final col = st == 'SYNCED' ? _ok : (st == 'ERROR' ? _bad : _warn);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(st == 'SYNCED' ? Icons.cloud_done : (st == 'ERROR' ? Icons.error_outline : Icons.cloud_upload_outlined), color: col),
                        title: Text((r['summary'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: Text(
                          st == 'ERROR'
                              ? 'Error: ${r['error_msg']}'
                              : (r['server_ref'] != null ? 'Invoice #${r['server_ref']} • ${r['created_at']}' : 'Queued locally • ${r['created_at']}'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Chip(
                          label: Text(st, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: col)),
                          backgroundColor: col.withOpacity(0.14),
                          side: BorderSide.none,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/* ---------------- CATALOG ---------------- */
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});
  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await LocalDb.instance.getMedicines(query: _ctrl.text);
    if (mounted) setState(() => _items = rows);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  onChanged: (_) => _load(),
                  decoration: const InputDecoration(hintText: 'Search cached catalog…', prefixIcon: Icon(Icons.search)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Refresh from server',
                onPressed: () async {
                  await SyncService.instance.refreshCatalog();
                  await _load();
                },
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _items.length,
            itemBuilder: (_, i) {
              final m = _items[i];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${m['generic_name']} • Rack ${m['rack']} • Batch ${m['fefo_batch']} (${m['fefo_expiry']})', style: const TextStyle(fontSize: 12)),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Rs. ${m['mrp']}', style: const TextStyle(color: _accent, fontWeight: FontWeight.bold)),
                      Text('${m['stock']} ${m['base_unit']}', style: const TextStyle(fontSize: 11, color: Colors.white60)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/* ---------------- COLD CHAIN ---------------- */
class ColdChainScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const ColdChainScreen({super.key, required this.onChanged});
  @override
  State<ColdChainScreen> createState() => _ColdChainScreenState();
}

class _ColdChainScreenState extends State<ColdChainScreen> {
  final _zone = TextEditingController(text: 'Fridge 1');
  final _temp = TextEditingController();
  final _note = TextEditingController();
  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await LocalDb.instance.getTemperatureLogs();
    if (mounted) setState(() => _logs = rows);
  }

  Future<void> _save() async {
    final val = double.tryParse(_temp.text);
    if (val == null) return;
    await LocalDb.instance.addTemperature(
      clientUuid: const Uuid().v4(),
      zone: _zone.text.trim().isEmpty ? 'Fridge 1' : _zone.text.trim(),
      readingC: val,
      note: _note.text.trim(),
    );
    _temp.clear();
    _note.clear();
    await _load();
    await widget.onChanged();
    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
      await SyncService.instance.syncAll();
      await _load();
      await widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Log Cold-Chain Temperature', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _zone, decoration: const InputDecoration(labelText: 'Zone'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _temp, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Temp (°C)'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note (optional)')),
                const SizedBox(height: 10),
                FilledButton(onPressed: _save, child: const Text('Save Reading (Offline-Safe)')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final l in _logs)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.thermostat, color: _accent),
              title: Text('${l['zone']} — ${l['reading_c']} °C', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${l['note']} • ${l['created_at']}', style: const TextStyle(fontSize: 12)),
              trailing: Text((l['status'] ?? '').toString(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: l['status'] == 'SYNCED' ? _ok : _warn)),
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
              ListTile(leading: const Icon(Icons.person_outline), title: const Text('Signed in as'), subtitle: Text(s.username)),
              ListTile(leading: const Icon(Icons.cloud_outlined), title: const Text('Server URL'), subtitle: Text(s.offlineDemo ? 'Offline Demo Mode (no server)' : s.serverUrl)),
              ListTile(leading: const Icon(Icons.schedule), title: const Text('Last Sync'), subtitle: Text(s.lastSyncAt ?? 'Never')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () async {
            await LocalDb.instance.seedDemoCatalog();
            await onChanged();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sample demo catalog loaded into SQLite.')));
            }
          },
          icon: const Icon(Icons.dataset_outlined),
          label: const Text('Load Sample Demo Catalog'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => s.logout(),
          icon: const Icon(Icons.logout, color: _bad),
          label: const Text('Sign Out', style: TextStyle(color: _bad)),
          style: OutlinedButton.styleFrom(side: BorderSide(color: _bad.withOpacity(0.5))),
        ),
      ],
    );
  }
}
