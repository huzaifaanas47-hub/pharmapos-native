import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import 'scanner.dart';

class _RecLine {
  Map<String, dynamic>? med;
  bool touched = false;
  final batchCtrl = TextEditingController(text: 'B-${DateFormat('yyyyMM').format(DateTime.now())}');
  final expCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 365))));
  final boxesCtrl = TextEditingController(text: '1');
  final stripsCtrl = TextEditingController(text: '0');
  final unitsCtrl = TextEditingController(text: '0');
  final costCtrl = TextEditingController();
  final mrpCtrl = TextEditingController();

  int get ups => (med?['units_per_strip'] as int?) ?? 1;
  int get spb => (med?['strips_per_box'] as int?) ?? 1;
  int get totalUnits => (int.tryParse(boxesCtrl.text) ?? 0) * ups * spb + (int.tryParse(stripsCtrl.text) ?? 0) * ups + (int.tryParse(unitsCtrl.text) ?? 0);
  double get lineCost {
    final c = double.tryParse(costCtrl.text) ?? 0;
    return (ups * spb) > 0 ? c * totalUnits / (ups * spb) : 0;
  }
}

class ReceivingScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const ReceivingScreen({super.key, required this.onChanged});

  @override
  State<ReceivingScreen> createState() => _ReceivingScreenState();
}

class _ReceivingScreenState extends State<ReceivingScreen> {
  final _supCtrl = TextEditingController();
  final _licCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _invCtrl = TextEditingController();
  final _dateCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
  List<Map<String, dynamic>> _meds = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _queue = [];
  final List<_RecLine> _lines = [_RecLine()];
  bool _busy = false;
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();

  /// Scanning the same medicine again adds a box to its line instead of starting a new one.
  void _scan(String raw) {
    String norm(Object? v) => '${v ?? ''}'.replaceFirst(RegExp(r'^0+'), '');
    final code = norm(cleanCode(raw));
    _scanCtrl.clear();
    _scanFocus.requestFocus();
    if (code.isEmpty) return;
    final med = _meds.where((m) => norm(m['gtin']) == code).firstOrNull;
    if (med == null) return showAppToast(context, 'Barcode not in the item list. Add it in Items first.');
    setState(() {
      var line = _lines.where((l) => l.touched && l.med?['id'] == med['id']).lastOrNull;
      if (line != null) {
        line.boxesCtrl.text = '${(int.tryParse(line.boxesCtrl.text) ?? 0) + 1}';
        return;
      }
      line = _lines.where((l) => !l.touched && l.costCtrl.text.isEmpty && l.mrpCtrl.text.isEmpty).firstOrNull;
      if (line == null) _lines.add(line = _RecLine());
      line.med = med;
      line.touched = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await LocalDb.instance.getMedicines();
    final su = await LocalDb.instance.getSuppliers();
    final q = await LocalDb.instance.getReceivingQueue();
    if (mounted) {
      setState(() {
        _meds = m;
        _suppliers = su;
        _queue = q;
        for (final l in _lines) {
          l.med ??= m.isNotEmpty ? m.first : null;
        }
      });
    }
  }

  double get _invoiceTotal => _lines.fold<double>(0, (s, l) => s + l.lineCost);

  Future<void> _receive() async {
    final valid = _lines.where((l) => l.med != null && l.totalUnits > 0).toList();
    if (valid.isEmpty) return showAppToast(context, 'Add at least 1 medicine with quantity.');
    final uuid = const Uuid().v4();
    final invNo = _invCtrl.text.trim().isEmpty ? 'PUR-${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}' : _invCtrl.text.trim();
    final supName = _supCtrl.text.trim().isEmpty ? 'General Supplier' : _supCtrl.text.trim();

    final payload = {
      'supplier': {'name': supName, 'drug_license_no': _licCtrl.text.trim().isEmpty ? 'N/A' : _licCtrl.text.trim(), 'address': _addrCtrl.text.trim().isEmpty ? 'Local Market' : _addrCtrl.text.trim()},
      'invoice_no': invNo,
      'purchase_date': _dateCtrl.text.trim(),
      'lines': valid.map((l) {
        final cost = double.tryParse(l.costCtrl.text) ?? 0;
        final mrp = double.tryParse(l.mrpCtrl.text) ?? cost;
        return {
          'medicine_id': l.med!['id'],
          'rack': l.med!['rack'] ?? '',
          'batch_no': l.batchCtrl.text.trim(),
          'expiry_date': l.expCtrl.text.trim(),
          'units_per_strip': l.ups,
          'strips_per_box': l.spb,
          'purchase_rate': cost.toStringAsFixed(2),
          'trade_price': cost.toStringAsFixed(2),
          'mrp': mrp.toStringAsFixed(2),
          'legacy': true,
          'legacy_confirmed': true,
          'boxes': int.tryParse(l.boxesCtrl.text) ?? 0,
          'strips': int.tryParse(l.stripsCtrl.text) ?? 0,
          'units': int.tryParse(l.unitsCtrl.text) ?? 0,
          'codes': [],
        };
      }).toList(),
    };

    setState(() => _busy = true);
    await LocalDb.instance.queueReceiving(clientUuid: uuid, supplierName: supName, invoiceNo: invNo, purchaseDate: _dateCtrl.text.trim(), total: _invoiceTotal, payload: payload);
    for (final l in valid) {
      await LocalDb.instance.addLocalStock(
        l.med!['id'] as int,
        l.totalUnits,
        batchNo: l.batchCtrl.text.trim(),
        expiry: l.expCtrl.text.trim(),
        mrp: double.tryParse(l.mrpCtrl.text),
        cost: double.tryParse(l.costCtrl.text),
      );
    }
    setState(() {
      _busy = false;
      _invCtrl.clear();
      _lines
        ..clear()
        ..add(_RecLine()..med = _meds.isNotEmpty ? _meds.first : null);
    });
    await _load();
    await widget.onChanged();
    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
      await SyncService.instance.syncAll();
      await _load();
    }
    if (mounted) showAppToast(context, 'Received ${valid.length} line(s) & queued for sync!');
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Supplier & Invoice', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (_suppliers.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DropdownButtonFormField<int?>(
                      value: null,
                      decoration: const InputDecoration(labelText: 'Quick-fill from saved distributor', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Choose saved distributor…')),
                        for (final s in _suppliers) DropdownMenuItem(value: s['id'] as int, child: Text(s['name'].toString())),
                      ],
                      onChanged: (id) {
                        if (id == null) return;
                        final s = _suppliers.firstWhere((e) => e['id'] == id);
                        setState(() {
                          _supCtrl.text = s['name'].toString();
                          _licCtrl.text = s['drug_license_no'].toString();
                          _addrCtrl.text = s['address'].toString();
                        });
                      },
                    ),
                  ),
                Row(children: [
                  Expanded(child: TextField(controller: _supCtrl, decoration: const InputDecoration(labelText: 'Supplier Name'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _invCtrl, decoration: const InputDecoration(labelText: 'Invoice No.'))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _licCtrl, decoration: const InputDecoration(labelText: 'Drug Licence #'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'))),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _scanCtrl,
          focusNode: _scanFocus,
          onSubmitted: _scan,
          decoration: const InputDecoration(labelText: 'Scan barcode (same item again = +1 box)', prefixIcon: Icon(Icons.qr_code_scanner)),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _lines.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Text('Line ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(width: 8),
                    Chip(label: Text('${_lines[i].totalUnits} units • Rs. ${_lines[i].lineCost.toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, color: AppColors.ok)), visualDensity: VisualDensity.compact),
                    const Spacer(),
                    if (_lines.length > 1) IconButton(onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(Icons.close, color: AppColors.bad, size: 19)),
                  ]),
                  const SizedBox(height: 8),
                  if (_meds.isNotEmpty)
                    DropdownButtonFormField<int>(
                      key: ValueKey(_lines[i].med?['id']),
                      value: _lines[i].med?['id'] as int?,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Medicine', isDense: true),
                      items: _meds.map((m) => DropdownMenuItem(value: m['id'] as int, child: Text('${m['name']} ${m['strength']} (Stk: ${m['stock']})', overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (id) {
                        final m = _meds.firstWhere((e) => e['id'] == id);
                        setState(() {
                          _lines[i].med = m;
                          _lines[i].mrpCtrl.text = ((m['mrp'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
                          _lines[i].costCtrl.text = ((m['cost'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
                        });
                      },
                    ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: _lines[i].batchCtrl, decoration: const InputDecoration(labelText: 'Batch #', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _lines[i].expCtrl, decoration: const InputDecoration(labelText: 'Expiry (YYYY-MM-DD)', isDense: true))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: _lines[i].boxesCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boxes', isDense: true))),
                    const SizedBox(width: 6),
                    Expanded(child: TextField(controller: _lines[i].stripsCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Strips', isDense: true))),
                    const SizedBox(width: 6),
                    Expanded(child: TextField(controller: _lines[i].unitsCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units', isDense: true))),
                    const SizedBox(width: 6),
                    Expanded(child: TextField(controller: _lines[i].costCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost/Box', isDense: true))),
                    const SizedBox(width: 6),
                    Expanded(child: TextField(controller: _lines[i].mrpCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'MRP/Box', isDense: true))),
                  ]),
                ],
              ),
            ),
          ),
        Row(children: [
          OutlinedButton.icon(onPressed: () => setState(() => _lines.add(_RecLine()..med = _meds.isNotEmpty ? _meds.first : null)), icon: const Icon(Icons.add), label: const Text('Add Line')),
          const Spacer(),
          Text('Total: Rs. ${_invoiceTotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.ok)),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: _busy || _meds.isEmpty ? null : _receive,
            icon: const Icon(Icons.download_done),
            label: Text(_busy ? 'Saving…' : 'Receive Stock'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
          ),
        ]),
        const SizedBox(height: 16),
        const Text('Receiving History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
        const SizedBox(height: 6),
        for (final r in _queue)
          Card(
            margin: const EdgeInsets.only(bottom: 7),
            child: ListTile(
              leading: Icon(r['status'] == 'SYNCED' ? Icons.cloud_done : Icons.cloud_upload_outlined, color: r['status'] == 'SYNCED' ? AppColors.ok : AppColors.warn),
              title: Text('${r['supplier_name']} • ${r['invoice_no']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              subtitle: Text('${r['purchase_date']} • ${r['status']}'),
              trailing: Text('Rs. ${((r['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent)),
            ),
          ),
      ],
    );
  }
}
