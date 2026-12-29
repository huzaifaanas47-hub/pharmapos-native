import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../utils/barcode_util.dart';
import '../utils/export_util.dart';

class InventoryScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const InventoryScreen({super.key, required this.onChanged});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _adjustments = [];
  int _tab = 0; // 0 = Products, 1 = Stock Adjustments Log
  String _filter = 'ALL';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await LocalDb.instance.getMedicines(query: _searchCtrl.text);
    final adj = await LocalDb.instance.getStockAdjustments();
    if (mounted) {
      setState(() {
        _items = rows;
        _adjustments = adj;
      });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final cutoff = DateTime.now().add(const Duration(days: 90));
    return _items.where((m) {
      final st = (m['stock'] as int?) ?? 0;
      final rl = (m['reorder_level'] as int?) ?? 0;
      if (_filter == 'LOW') return st > 0 && rl > 0 && st <= rl;
      if (_filter == 'OUT') return st <= 0;
      if (_filter == 'PENDING') return m['sync_status'] == 'PENDING';
      if (_filter == 'EXPIRING') {
        final s = (m['fefo_expiry'] ?? '').toString();
        final d = s.length >= 10 ? DateTime.tryParse(s.substring(0, 10)) : null;
        return d != null && d.isBefore(cutoff);
      }
      return true;
    }).toList();
  }

  Future<void> _adjustStockDialog(Map<String, dynamic> m) async {
    final oldQty = (m['stock'] as int?) ?? 0;
    final ups = (m['units_per_strip'] as int?) ?? 1;
    final spb = (m['strips_per_box'] as int?) ?? 1;
    var mode = 'add';
    var unit = 'unit';
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final amt = int.tryParse(amtCtrl.text) ?? 0;
          final delta = amt * (unit == 'box' ? ups * spb : (unit == 'strip' ? ups : 1));
          final target = mode == 'set' ? delta : (oldQty + (mode == 'add' ? delta : -delta));
          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: Text('Adjust Stock — ${m['name']}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'add', label: Text('Add')),
                    ButtonSegment(value: 'deduct', label: Text('Deduct')),
                    ButtonSegment(value: 'set', label: Text('Set')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setD(() => mode = s.first),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: amtCtrl, onChanged: (_) => setD(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Qty'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: unit,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      items: const [
                        DropdownMenuItem(value: 'unit', child: Text('Units')),
                        DropdownMenuItem(value: 'strip', child: Text('Strips')),
                        DropdownMenuItem(value: 'box', child: Text('Boxes')),
                      ],
                      onChanged: (v) => setD(() => unit = v ?? 'unit'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text('Now: $oldQty  →  After: ${target < 0 ? 0 : target} ${m['base_unit']}', style: const TextStyle(color: AppColors.ok, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Reason *')),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (reasonCtrl.text.trim().isEmpty) return;
                  await LocalDb.instance.adjustStock(
                    medicineId: m['id'] as int,
                    medicineName: '${m['name']} ${m['strength']}'.trim(),
                    mode: mode,
                    oldQty: oldQty,
                    newQty: target,
                    reason: reasonCtrl.text.trim(),
                    approvedBy: SyncService.instance.fullName,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  await widget.onChanged();
                  if (mounted) showAppToast(context, 'Stock updated & logged.');
                },
                child: const Text('Approve'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showBarcodeModal(Map<String, dynamic> m) async {
    final code = (m['gtin'] ?? '').toString();
    final qtyCtrl = TextEditingController(text: '12');
    var thermal = false;
    final st = await LocalDb.instance.getStoreSettings();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text('Barcode Label — ${m['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BarcodePreview(code: code, title: st['store_name'].toString(), price: 'Rs. ${m['mrp']} / box'),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Copies', isDense: true))),
                const SizedBox(width: 8),
                ChoiceChip(label: const Text('Thermal 50mm'), selected: thermal, onSelected: (v) => setD(() => thermal = v)),
              ]),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                final path = await ExportUtil.printBarcodeLabelsHtml(
                  storeName: st['store_name'].toString(),
                  itemName: '${m['name']} ${m['strength']}'.trim(),
                  code: code,
                  priceLabel: 'Rs. ${m['mrp']} / box',
                  qty: (int.tryParse(qtyCtrl.text) ?? 12).clamp(1, 120),
                  thermal: thermal,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) showAppToast(context, 'Labels saved & opened: $path');
              },
              icon: const Icon(Icons.print, size: 16),
              label: const Text('Print Labels'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openItemForm([Map<String, dynamic>? existing]) async {
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final genCtrl = TextEditingController(text: existing?['generic_name']?.toString() ?? '');
    final strCtrl = TextEditingController(text: existing?['strength']?.toString() ?? '');
    final mfrCtrl = TextEditingController(text: existing?['manufacturer']?.toString() ?? '');
    final rackCtrl = TextEditingController(text: existing?['rack']?.toString() ?? '');
    final gtinCtrl = TextEditingController(text: existing?['gtin']?.toString() ?? '');
    final drapCtrl = TextEditingController(text: existing?['drap_reg_no']?.toString() ?? '');
    final upsCtrl = TextEditingController(text: (existing?['units_per_strip'] ?? 10).toString());
    final spbCtrl = TextEditingController(text: (existing?['strips_per_box'] ?? 1).toString());
    final reorderCtrl = TextEditingController(text: (existing?['reorder_level'] ?? 5).toString());
    final taxCtrl = TextEditingController(text: (existing?['tax_rate'] ?? 0).toString());
    var dosageForm = existing?['dosage_form']?.toString() ?? 'Tablet';
    var baseUnit = existing?['base_unit']?.toString() ?? 'Tablet';
    var schB = (existing?['is_schedule_b'] ?? 0) == 1;
    var schD = (existing?['is_schedule_d'] ?? 0) == 1;
    var schE = (existing?['is_schedule_e'] ?? 0) == 1;
    var schG = (existing?['is_schedule_g'] ?? 0) == 1;
    var cold = (existing?['requires_cold_chain'] ?? 0) == 1;
    var rx = (existing?['needs_rx'] ?? 0) == 1;
    var openStock = false;
    var aiBusy = false;
    var aiNote = '';
    final mfrFocus = FocusNode();
    final companies = (await LocalDb.instance.getMedicines()).map((m) => (m['manufacturer'] ?? '').toString().trim()).where((c) => c.isNotEmpty && c != 'General').toSet().toList()..sort();
    final openBatchCtrl = TextEditingController(text: 'B-${DateFormat('yyyyMM').format(DateTime.now())}');
    final openExpCtrl = TextEditingController(text: DateFormat('yyyy-MM').format(DateTime.now().add(const Duration(days: 365))));
    final openQtyCtrl = TextEditingController(text: '1');
    final openCostCtrl = TextEditingController();
    final openMrpCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final ups = int.tryParse(upsCtrl.text) ?? 1;
          final spb = int.tryParse(spbCtrl.text) ?? 1;
          final totalPerBox = ups * spb;
          final mrpVal = double.tryParse(openMrpCtrl.text) ?? 0;

          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.border)),
            title: Text(existing == null ? 'Add New Item' : 'Edit Item', style: const TextStyle(fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(child: TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Brand / Product Name *'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: strCtrl, decoration: const InputDecoration(labelText: 'Strength / Size'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: genCtrl, decoration: const InputDecoration(labelText: 'Generic Name'))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RawAutocomplete<String>(
                          textEditingController: mfrCtrl,
                          focusNode: mfrFocus,
                          optionsBuilder: (v) {
                            final q = v.text.trim().toLowerCase();
                            if (companies.any((c) => c.toLowerCase() == q)) return companies;
                            return companies.where((c) => c.toLowerCase().contains(q));
                          },
                          fieldViewBuilder: (_, c, f, __) => TextField(controller: c, focusNode: f, decoration: const InputDecoration(labelText: 'Company / Mfr', suffixIcon: Icon(Icons.arrow_drop_down))),
                          optionsViewBuilder: (_, select, options) => Align(
                            alignment: Alignment.topLeft,
                            child: Material(
                              elevation: 8,
                              borderRadius: BorderRadius.circular(12),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 200, maxWidth: 260),
                                child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                                  for (final o in options) ListTile(dense: true, title: Text(o), onTap: () => select(o)),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: ['Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Drops', 'Sanitizer', 'General item'].contains(dosageForm) ? dosageForm : 'General item',
                          decoration: const InputDecoration(labelText: 'Item Type'),
                          items: const ['Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Drops', 'Sanitizer', 'General item']
                              .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                              .toList(),
                          onChanged: (v) => setD(() {
                            dosageForm = v ?? 'Tablet';
                            baseUnit = (dosageForm == 'Tablet' || dosageForm == 'Capsule') ? dosageForm : (dosageForm == 'Syrup' || dosageForm == 'Drops' ? 'Bottle' : 'Piece');
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: rackCtrl, decoration: const InputDecoration(labelText: 'Rack No.'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: drapCtrl, decoration: const InputDecoration(labelText: 'DRAP Reg #'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: upsCtrl, onChanged: (_) => setD(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units/Strip'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: spbCtrl, onChanged: (_) => setD(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Strips/Box'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: reorderCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min Stock'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: taxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tax %'))),
                    ]),
                    if (totalPerBox > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('1 Box = $totalPerBox $baseUnit${mrpVal > 0 ? ' • Rs. ${(mrpVal / totalPerBox).toStringAsFixed(2)} / $baseUnit' : ''}', style: const TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.bold)),
                      ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: TextField(controller: gtinCtrl, onChanged: (_) => setD(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Barcode / GTIN'))),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(onPressed: () => setD(() => gtinCtrl.text = BarcodeUtil.generateInternal()), icon: const Icon(Icons.auto_awesome, size: 17), label: const Text('Auto')),
                    ]),
                    if (BarcodeUtil.toEan13(gtinCtrl.text) != null) ...[
                      const SizedBox(height: 10),
                      Center(child: BarcodePreview(code: gtinCtrl.text, title: '${nameCtrl.text} ${strCtrl.text}'.trim(), price: mrpVal > 0 ? 'Rs. ${mrpVal.toStringAsFixed(2)} / box' : null, height: 38)),
                    ],
                    if (existing == null) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(value: openStock, onChanged: (v) => setD(() => openStock = v), title: const Text('Add Initial Opening Stock', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)), contentPadding: EdgeInsets.zero),
                      if (openStock)
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                          child: Column(children: [
                            Row(children: [
                              Expanded(child: TextField(controller: openBatchCtrl, decoration: const InputDecoration(labelText: 'Batch #', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: openExpCtrl, decoration: const InputDecoration(labelText: 'Expiry (YYYY-MM)', isDense: true))),
                            ]),
                            const SizedBox(height: 8),
                            Row(children: [
                              Expanded(child: TextField(controller: openQtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boxes', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: openCostCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost/Box', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: openMrpCtrl, onChanged: (_) => setD(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'MRP/Box', isDense: true))),
                            ]),
                          ]),
                        ),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: aiBusy
                          ? null
                          : () async {
                              setD(() { aiBusy = true; aiNote = ''; });
                              try {
                                final r = await SyncService.instance.classify(nameCtrl.text.trim(), genCtrl.text.trim(), strCtrl.text.trim());
                                if (!ctx.mounted) return;
                                setD(() {
                                  if (r['known'] != true) {
                                    aiNote = 'AI does not know this medicine. Tick the boxes yourself.';
                                    return;
                                  }
                                  schB = schB || r['is_schedule_b'] == true;
                                  schD = schD || r['is_schedule_d'] == true;
                                  schE = schE || r['is_schedule_e'] == true;
                                  schG = schG || r['is_schedule_g'] == true;
                                  rx = rx || r['needs_rx'] == true;
                                  aiNote = '${r['reason'] ?? ''} CHECK the ticks before you save.';
                                });
                              } catch (e) {
                                if (ctx.mounted) setD(() => aiNote = '$e');
                              }
                              if (ctx.mounted) setD(() => aiBusy = false);
                            },
                      icon: const Icon(Icons.auto_awesome, size: 17),
                      label: Text(aiBusy ? 'Asking AI…' : 'AI: check prescription and schedule'),
                    ),
                    if (aiNote.isNotEmpty) Text(aiNote, style: const TextStyle(fontSize: 12, color: AppColors.warn)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 4, children: [
                      FilterChip(label: const Text('Sch B'), selected: schB, onSelected: (v) => setD(() => schB = v)),
                      FilterChip(label: const Text('Sch D'), selected: schD, onSelected: (v) => setD(() => schD = v)),
                      FilterChip(label: const Text('Sch E'), selected: schE, onSelected: (v) => setD(() => schE = v)),
                      FilterChip(label: const Text('Sch G'), selected: schG, onSelected: (v) => setD(() => schG = v)),
                      FilterChip(label: const Text('Cold'), selected: cold, onSelected: (v) => setD(() => cold = v)),
                      FilterChip(label: const Text('Rx'), selected: rx, onSelected: (v) => setD(() => rx = v)),
                    ]),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  final openQtyBoxes = openStock ? (int.tryParse(openQtyCtrl.text) ?? 0) : 0;
                  final addUnits = openQtyBoxes * ups * spb;
                  final payload = {
                    if (existing != null && (existing['id'] as int) > 0) 'id': existing['id'],
                    'name': nameCtrl.text.trim(),
                    'generic_name': genCtrl.text.trim().isEmpty ? nameCtrl.text.trim() : genCtrl.text.trim(),
                    'strength': strCtrl.text.trim(),
                    'manufacturer': mfrCtrl.text.trim().isEmpty ? 'General' : mfrCtrl.text.trim(),
                    'dosage_form': dosageForm,
                    'base_unit': baseUnit,
                    'rack': rackCtrl.text.trim(),
                    'drap_reg_no': drapCtrl.text.trim(),
                    'gtin': gtinCtrl.text.trim(),
                    'units_per_strip': ups,
                    'strips_per_box': spb,
                    'reorder_level': int.tryParse(reorderCtrl.text) ?? 0,
                    'tax_rate': taxCtrl.text.trim().isEmpty ? '0' : taxCtrl.text.trim(),
                    'is_schedule_b': schB,
                    'is_schedule_d': schD,
                    'is_schedule_e': schE,
                    'is_schedule_g': schG,
                    'requires_cold_chain': cold,
                    'needs_rx': rx,
                    if (existing == null && openStock && openQtyBoxes > 0) ...{
                      'opening_enabled': true,
                      'opening_batch': openBatchCtrl.text.trim(),
                      'opening_expiry': openExpCtrl.text.trim(),
                      'opening_unit': 'box',
                      'opening_qty': openQtyBoxes,
                      'opening_cost': double.tryParse(openCostCtrl.text) ?? 0,
                      'opening_mrp': double.tryParse(openMrpCtrl.text) ?? 0,
                    },
                  };
                  await LocalDb.instance.saveLocalMedicine(
                    existingId: existing?['id'] as int?,
                    clientUuid: const Uuid().v4(),
                    med: {
                      ...payload,
                      'stock': existing != null ? existing['stock'] : addUnits,
                      'mrp': openStock && mrpVal > 0 ? mrpVal : (existing?['mrp'] ?? 0),
                      'cost': openStock ? (double.tryParse(openCostCtrl.text) ?? 0) : (existing?['cost'] ?? 0),
                      'fefo_batch': openStock ? openBatchCtrl.text.trim() : (existing?['fefo_batch'] ?? ''),
                      'fefo_expiry': openStock ? '${openExpCtrl.text.trim()}-28' : (existing?['fefo_expiry'] ?? ''),
                    },
                    apiPayload: payload,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  await widget.onChanged();
                  if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
                    await SyncService.instance.syncAll();
                    await _load();
                  }
                  if (mounted) showAppToast(context, 'Item saved!');
                },
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                child: const Text('Save Item', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(children: [
            Expanded(child: TextField(controller: _searchCtrl, onChanged: (_) => _load(), decoration: const InputDecoration(hintText: 'Search name, generic, rack, batch, company…', prefixIcon: Icon(Icons.search)))),
            const SizedBox(width: 8),
            SegmentedButton<int>(segments: const [ButtonSegment(value: 0, label: Text('Items')), ButtonSegment(value: 1, label: Text('Adj Log'))], selected: {_tab}, onSelectionChanged: (s) => setState(() => _tab = s.first)),
            const SizedBox(width: 8),
            FilledButton.icon(onPressed: () => _openItemForm(), icon: const Icon(Icons.add, size: 18), label: const Text('Add Item'), style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320))),
          ]),
        ),
        if (_tab == 0)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in const [('ALL', 'All'), ('LOW', 'Low'), ('OUT', 'Out'), ('EXPIRING', 'Expiring ≤90d'), ('PENDING', 'Unsynced')])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(f.$2, style: const TextStyle(fontSize: 12)), selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1))),
              ],
            ),
          ),
        Expanded(
          child: _tab == 0
              ? (list.isEmpty
                  ? const Center(child: Text('No items match.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final m = list[i];
                        final stock = (m['stock'] as int?) ?? 0;
                        final hasCode = (m['gtin'] ?? '').toString().isNotEmpty;
                        final quar = (m['is_quarantined'] ?? 0) == 1;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                              if ((m['rack'] ?? '').toString().isNotEmpty) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.16), borderRadius: BorderRadius.circular(6)), child: Text('Rack ${m['rack']}', style: const TextStyle(fontSize: 10, color: AppColors.warn, fontWeight: FontWeight.bold))),
                              if (quar) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.2), borderRadius: BorderRadius.circular(6)), child: const Text('RECALLED', style: TextStyle(fontSize: 10, color: AppColors.bad, fontWeight: FontWeight.bold))),
                            ]),
                            subtitle: Text('${m['generic_name']} • ${m['manufacturer'] ?? ''} • Batch ${m['fefo_batch'] ?? '—'} (${m['fefo_expiry'] ?? '—'})', style: const TextStyle(fontSize: 11.5)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                  Text('Rs. ${m['mrp']}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.bold, fontSize: 12.5)),
                                  Text('$stock ${m['base_unit']}', style: TextStyle(fontSize: 11, color: stock <= 0 ? AppColors.bad : AppColors.ok, fontWeight: FontWeight.w600)),
                                ]),
                                IconButton(tooltip: 'Adjust Stock', onPressed: () => _adjustStockDialog(m), icon: const Icon(Icons.tune, size: 19, color: AppColors.warn)),
                                if (hasCode) IconButton(tooltip: 'Barcode Labels', onPressed: () => _showBarcodeModal(m), icon: const Icon(Icons.qr_code_2, color: AppColors.ok)),
                                IconButton(tooltip: 'Edit', onPressed: () => _openItemForm(m), icon: const Icon(Icons.edit_outlined, size: 19)),
                                IconButton(
                                  tooltip: 'Remove',
                                  onPressed: () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        backgroundColor: AppColors.surface,
                                        title: const Text('Remove Item?'),
                                        content: Text('Remove "${m['name']}" from catalog?'),
                                        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove'))],
                                      ),
                                    );
                                    if (ok == true) {
                                      await LocalDb.instance.deleteLocalMedicine(m['id'] as int);
                                      if ((m['id'] as int) > 0) SyncService.instance.postDirect('/api/medicines/delete', {'id': m['id']});
                                      await _load();
                                      await widget.onChanged();
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.bad),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ))
              : (_adjustments.isEmpty
                  ? const Center(child: Text('No stock overrides logged yet.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _adjustments.length,
                      itemBuilder: (_, i) {
                        final a = _adjustments[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 7),
                          child: ListTile(
                            leading: const Icon(Icons.tune, color: AppColors.warn),
                            title: Text('${a['medicine_name']} (${a['old_qty']} → ${a['new_qty']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${a['mode'].toString().toUpperCase()} • ${a['reason']} • ${a['created_at'].toString().substring(0, 16)}'),
                          ),
                        );
                      },
                    )),
        ),
      ],
    );
  }
}
