import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';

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
  final _batchCtrl = TextEditingController(text: 'B-${DateFormat('yyyyMM').format(DateTime.now())}');
  final _expCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 365))));
  final _boxesCtrl = TextEditingController(text: '1');
  final _costCtrl = TextEditingController();
  final _tradeCtrl = TextEditingController();
  final _mrpCtrl = TextEditingController();

  List<Map<String, dynamic>> _meds = [];
  List<Map<String, dynamic>> _queue = [];
  Map<String, dynamic>? _selectedMed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await LocalDb.instance.getMedicines();
    final q = await LocalDb.instance.getReceivingQueue();
    if (mounted) {
      setState(() {
        _meds = m;
        _queue = q;
        if (_selectedMed == null && m.isNotEmpty) _selectedMed = m.first;
      });
    }
  }

  Future<void> _receive() async {
    if (_selectedMed == null) return showAppToast(context, 'Choose a medicine first.');
    final boxes = int.tryParse(_boxesCtrl.text) ?? 0;
    final cost = double.tryParse(_costCtrl.text) ?? 0;
    final trade = double.tryParse(_tradeCtrl.text) ?? cost;
    final mrp = double.tryParse(_mrpCtrl.text) ?? trade;
    if (boxes < 1) return showAppToast(context, 'Enter 1 or more boxes.');

    final ups = (_selectedMed!['units_per_strip'] as int?) ?? 1;
    final spb = (_selectedMed!['strips_per_box'] as int?) ?? 1;
    final baseQty = boxes * ups * spb;
    final total = boxes * cost;
    final uuid = const Uuid().v4();

    final payload = {
      'supplier': {
        'name': _supCtrl.text.trim().isEmpty ? 'General Supplier' : _supCtrl.text.trim(),
        'drug_license_no': _licCtrl.text.trim().isEmpty ? 'N/A' : _licCtrl.text.trim(),
        'address': _addrCtrl.text.trim().isEmpty ? 'Local Market' : _addrCtrl.text.trim(),
      },
      'invoice_no': _invCtrl.text.trim().isEmpty ? 'PUR-${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}' : _invCtrl.text.trim(),
      'purchase_date': _dateCtrl.text.trim(),
      'lines': [
        {
          'medicine_id': _selectedMed!['id'],
          'rack': _selectedMed!['rack'] ?? '',
          'batch_no': _batchCtrl.text.trim(),
          'expiry_date': _expCtrl.text.trim(),
          'units_per_strip': ups,
          'strips_per_box': spb,
          'purchase_rate': cost.toStringAsFixed(2),
          'trade_price': trade.toStringAsFixed(2),
          'mrp': mrp.toStringAsFixed(2),
          'legacy': true,
          'legacy_confirmed': true,
          'boxes': boxes,
          'strips': 0,
          'units': 0,
          'codes': [],
        }
      ],
    };

    setState(() => _busy = true);
    await LocalDb.instance.queueReceiving(
      clientUuid: uuid,
      supplierName: payload['supplier'] is Map ? (payload['supplier'] as Map)['name'].toString() : 'Supplier',
      invoiceNo: payload['invoice_no'].toString(),
      purchaseDate: _dateCtrl.text.trim(),
      total: total,
      payload: payload,
    );
    await LocalDb.instance.addLocalStock(
      _selectedMed!['id'] as int,
      baseQty,
      batchNo: _batchCtrl.text.trim(),
      expiry: _expCtrl.text.trim(),
      mrp: mrp > 0 ? mrp : null,
      cost: cost > 0 ? cost : null,
    );
    setState(() => _busy = false);
    _boxesCtrl.text = '1';
    _invCtrl.clear();
    await _load();
    await widget.onChanged();

    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
      await SyncService.instance.syncAll();
      await _load();
      await widget.onChanged();
    }
    if (mounted) showAppToast(context, 'Added $baseQty units locally & queued for sync!');
  }

  @override
  Widget build(BuildContext context) {
    final boxes = int.tryParse(_boxesCtrl.text) ?? 0;
    final ups = (_selectedMed?['units_per_strip'] as int?) ?? 1;
    final spb = (_selectedMed?['strips_per_box'] as int?) ?? 1;
    final totalUnits = boxes * ups * spb;
    final totalCost = boxes * (double.tryParse(_costCtrl.text) ?? 0);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Receive Stock (Offline-First)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _supCtrl, decoration: const InputDecoration(labelText: 'Supplier Name'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _invCtrl, decoration: const InputDecoration(labelText: 'Invoice No.'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _licCtrl, decoration: const InputDecoration(labelText: 'Drug Licence #'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'))),
                  ],
                ),
                const SizedBox(height: 12),
                if (_meds.isEmpty)
                  const Text('No medicines cached yet. Add an item in Inventory or sync catalog first.', style: TextStyle(color: AppColors.warn))
                else
                  DropdownButtonFormField<int>(
                    value: _selectedMed?['id'] as int?,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Medicine'),
                    items: _meds
                        .map((m) => DropdownMenuItem<int>(
                              value: m['id'] as int,
                              child: Text('${m['name']} ${m['strength']} (In stock: ${m['stock']})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (id) {
                      final m = _meds.firstWhere((e) => e['id'] == id);
                      setState(() {
                        _selectedMed = m;
                        _mrpCtrl.text = ((m['mrp'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
                        _costCtrl.text = ((m['cost'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
                      });
                    },
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _batchCtrl, decoration: const InputDecoration(labelText: 'Batch #'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _expCtrl, decoration: const InputDecoration(labelText: 'Expiry (YYYY-MM-DD)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _boxesCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boxes'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _costCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost / Box'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _mrpCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'MRP / Box'))),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.ok.withOpacity(0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.ok.withOpacity(0.35))),
                  child: Text(
                    'Total Adding: $totalUnits ${_selectedMed?['base_unit'] ?? 'unit'} • Invoice Cost: Rs. ${totalCost.toStringAsFixed(2)}',
                    style: const TextStyle(color: AppColors.ok, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy || _meds.isEmpty ? null : _receive,
                  icon: const Icon(Icons.download_done),
                  label: Text(_busy ? 'Saving…' : 'Receive Stock'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320), padding: const EdgeInsets.symmetric(vertical: 14)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text('Recent Receiving Entries', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
        const SizedBox(height: 6),
        if (_queue.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('No receiving entries yet.', style: TextStyle(color: Colors.white54)))),
        for (final r in _queue)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(r['status'] == 'SYNCED' ? Icons.cloud_done : Icons.cloud_upload_outlined, color: r['status'] == 'SYNCED' ? AppColors.ok : AppColors.warn),
              title: Text('${r['supplier_name']} • ${r['invoice_no']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              subtitle: Text('${r['purchase_date']} • ${r['status']}${r['error_msg'] != null ? ' • ${r['error_msg']}' : ''}', style: const TextStyle(fontSize: 11.5)),
              trailing: Text('Rs. ${((r['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent)),
            ),
          ),
      ],
    );
  }
}
