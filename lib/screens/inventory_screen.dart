import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../utils/ai_media.dart';
import '../utils/barcode_util.dart';
import '../utils/export_util.dart';

const List<String> _kItemTypes = [
  'Tablet',
  'Capsule',
  'Syrup',
  'Suspension',
  'Injection',
  'Drops',
  'Cream',
  'Ointment',
  'Gel',
  'Spray',
  'Inhaler',
  'Sachet',
  'Infusion',
  'Sanitizer',
  'Cosmetic',
  'Device',
  'General item',
];

class InventoryScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const InventoryScreen({super.key, required this.onChanged});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _searchCtrl = TextEditingController();
  final _askCtrl = TextEditingController();
  final List<Map<String, String>> _aiChat = [];
  bool _askBusy = false;

  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _adjustments = [];
  int _tab = 0; // 0 = Products, 1 = Stock Adjustments Log, 2 = Ask AI
  String _filter = 'ALL';

  @override
  void initState() {
    super.initState();
    SyncService.instance.dataVersion.addListener(_onRemoteChange);
    _load();
  }

  void _onRemoteChange() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    SyncService.instance.dataVersion.removeListener(_onRemoteChange);
    super.dispose();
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
      if (_filter == 'RECALLED') return (m['is_quarantined'] ?? 0) == 1;
      if (_filter == 'COLD') return (m['requires_cold_chain'] ?? 0) == 1;
      if (_filter == 'CTRL') {
        return (m['is_schedule_b'] ?? 0) == 1 ||
            (m['is_schedule_d'] ?? 0) == 1 ||
            (m['is_schedule_e'] ?? 0) == 1 ||
            (m['is_schedule_g'] ?? 0) == 1;
      }
      if (_filter == 'PENDING') return m['sync_status'] == 'PENDING';
      if (_filter == 'EXPIRING') {
        final s = (m['fefo_expiry'] ?? '').toString();
        final d = s.length >= 10 ? DateTime.tryParse(s.substring(0, 10)) : null;
        return d != null && d.isBefore(cutoff);
      }
      return true;
    }).toList();
  }

  Future<void> _exportCsv() async {
    final csv = ExportUtil.toCsv(
      ['ID', 'Name', 'Strength', 'Generic', 'Manufacturer', 'Form', 'Rack', 'DRAP Reg', 'GTIN', 'Stock', 'Unit', 'Cost', 'MRP', 'Batch', 'Expiry', 'SchB', 'SchD', 'SchE', 'SchG', 'Cold', 'Rx'],
      _filtered
          .map((m) => [
                m['id'],
                m['name'],
                m['strength'],
                m['generic_name'],
                m['manufacturer'],
                m['dosage_form'],
                m['rack'],
                m['drap_reg_no'],
                m['gtin'],
                m['stock'],
                m['base_unit'],
                m['cost'],
                m['mrp'],
                m['fefo_batch'],
                m['fefo_expiry'],
                m['is_schedule_b'],
                m['is_schedule_d'],
                m['is_schedule_e'],
                m['is_schedule_g'],
                m['requires_cold_chain'],
                m['needs_rx'],
              ])
          .toList(),
    );
    final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
    final path = await ExportUtil.saveFile('inventory-$stamp.csv', csv, openOnWindows: true);
    if (mounted) showAppToast(context, 'Inventory exported: $path');
  }

  Future<void> _askAi([String? preset]) async {
    final q = (preset ?? _askCtrl.text).trim();
    if (q.isEmpty || _askBusy) return;
    _askCtrl.clear();
    setState(() {
      _aiChat.add({'role': 'user', 'text': q});
      _askBusy = true;
    });
    try {
      final r = await SyncService.instance.apiPost('/api/ai-ask', {'question': q}, timeout: const Duration(seconds: 60));
      setState(() {
        _aiChat.add({'role': 'ai', 'text': (r['answer'] ?? 'No answer returned.').toString()});
      });
    } catch (e) {
      setState(() {
        _aiChat.add({'role': 'err', 'text': e.toString().replaceFirst('Exception: ', '')});
      });
    } finally {
      if (mounted) setState(() => _askBusy = false);
    }
  }

  Future<void> _adjustStockDialog(Map<String, dynamic> m) async {
    final oldQty = (m['stock'] as int?) ?? 0;
    final ups = (m['units_per_strip'] as int?) ?? 1;
    final spb = (m['strips_per_box'] as int?) ?? 1;
    final qps = await LocalDb.instance.getQualifiedPersons();
    if (!mounted) return;
    var mode = 'add';
    var unit = 'unit';
    int? qpId = qps.isNotEmpty ? (qps.first['id'] as int?) : null;
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final pinCtrl = TextEditingController();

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
            content: SingleChildScrollView(
              child: Column(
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
                  if (!SyncService.instance.offlineDemo && qps.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      value: qpId,
                      decoration: const InputDecoration(labelText: 'Approved By (for Web Sync)'),
                      items: [for (final q in qps) DropdownMenuItem(value: q['id'] as int, child: Text('${q['full_name']}'))],
                      onChanged: (v) => setD(() => qpId = v),
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: pinCtrl, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Approval PIN (4–6 digits) *', counterText: '')),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (reasonCtrl.text.trim().isEmpty) {
                    showAppToast(context, 'Enter a reason.', isError: true);
                    return;
                  }
                  final needPin = !SyncService.instance.offlineDemo && (m['id'] as int) > 0 && qps.isNotEmpty;
                  if (needPin && pinCtrl.text.trim().length < 4) {
                    showAppToast(context, 'Enter your 4–6 digit approval PIN to sync to web.', isError: true);
                    return;
                  }
                  final clamped = target < 0 ? 0 : target;
                  final matchQp = qps.where((q) => q['id'] == qpId).toList();
                  final approverName = matchQp.isNotEmpty ? matchQp.first['full_name'].toString() : SyncService.instance.fullName;
                  await LocalDb.instance.adjustStock(
                    medicineId: m['id'] as int,
                    medicineName: '${m['name']} ${m['strength']}'.trim(),
                    mode: mode,
                    oldQty: oldQty,
                    newQty: clamped,
                    reason: reasonCtrl.text.trim(),
                    approvedBy: approverName,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  await widget.onChanged();
                  if (!SyncService.instance.offlineDemo && (m['id'] as int) > 0) {
                    await SyncService.instance.queueMutation(
                      endpoint: '/api/stock/adjust-medicine',
                      kind: 'ADJUST',
                      summary: 'Adjust ${m['name']}: $oldQty → $clamped',
                      payload: {
                        'medicine_id': m['id'],
                        'mode': mode,
                        'old_qty': oldQty,
                        'new_qty': clamped,
                        'reason': reasonCtrl.text.trim(),
                        if (qpId != null && qpId! > 0) 'qp_id': qpId,
                        'pin': pinCtrl.text.trim(),
                      },
                    );
                    await _load();
                    await widget.onChanged();
                  }
                  if (mounted) showAppToast(context, 'Stock updated & syncing.');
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
    final quickSearchCtrl = TextEditingController();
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
    final openBatchCtrl = TextEditingController(text: 'B-${DateFormat('yyyyMM').format(DateTime.now())}');
    final openExpCtrl = TextEditingController(text: DateFormat('yyyy-MM').format(DateTime.now().add(const Duration(days: 365))));
    final openQtyCtrl = TextEditingController(text: '1');
    final openCostCtrl = TextEditingController();
    final openMrpCtrl = TextEditingController();

    // AI & Catalog Quick-Copy State
    List<Map<String, dynamic>> hits = [];
    List<Map<String, dynamic>> googleItems = [];
    List<Map<String, dynamic>> googleSources = [];
    var aiBusy = false;
    var aiNote = '';
    var googleBusy = false;
    var googleNote = '';
    var classifyBusy = false;
    var classifyNote = '';
    Timer? debounce;

    void applyCatalogHit(Map<String, dynamic> h, StateSetter setD) {
      setD(() {
        if ((h['name'] ?? '').toString().isNotEmpty) nameCtrl.text = h['name'].toString();
        if ((h['generic_name'] ?? '').toString().isNotEmpty) genCtrl.text = h['generic_name'].toString();
        if ((h['strength'] ?? '').toString().isNotEmpty) strCtrl.text = h['strength'].toString();
        if ((h['manufacturer'] ?? '').toString().isNotEmpty) mfrCtrl.text = h['manufacturer'].toString();
        if ((h['drap_reg_no'] ?? '').toString().isNotEmpty) drapCtrl.text = h['drap_reg_no'].toString();
        if ((h['gtin'] ?? '').toString().isNotEmpty) gtinCtrl.text = h['gtin'].toString();
        final df = (h['dosage_form'] ?? '').toString();
        if (df.isNotEmpty) {
          dosageForm = _kItemTypes.contains(df) ? df : 'General item';
          baseUnit = (dosageForm == 'Tablet' || dosageForm == 'Capsule') ? dosageForm : (dosageForm == 'Syrup' || dosageForm == 'Drops' ? 'Bottle' : 'Piece');
        }
        final u = int.tryParse((h['units_per_strip'] ?? '').toString());
        final s = int.tryParse((h['strips_per_box'] ?? '').toString());
        if (u != null && u > 0) upsCtrl.text = u.toString();
        if (s != null && s > 0) spbCtrl.text = s.toString();
        final mrp = double.tryParse((h['mrp'] ?? '').toString()) ?? 0;
        if (mrp > 0 && openMrpCtrl.text.isEmpty) openMrpCtrl.text = mrp.toStringAsFixed(2);
        if (h['needs_rx'] == true) rx = true;
        if (h['is_schedule_b'] == true) schB = true;
        if (h['is_schedule_d'] == true) schD = true;
        if (h['is_schedule_e'] == true) schE = true;
        if (h['is_schedule_g'] == true) schG = true;
        if (h['requires_cold_chain'] == true) cold = true;
        hits = [];
      });
    }

    var reopenAfter = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final ups = int.tryParse(upsCtrl.text) ?? 1;
          final spb = int.tryParse(spbCtrl.text) ?? 1;
          final totalPerBox = ups * spb;
          final mrpVal = double.tryParse(openMrpCtrl.text) ?? 0;

          Future<void> saveItem({required bool addNext}) async {
            if (nameCtrl.text.trim().isEmpty) {
              showAppToast(context, 'Brand / product name is required.', isError: true);
              return;
            }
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
            reopenAfter = addNext;
            if (ctx.mounted) Navigator.pop(ctx);
            await _load();
            await widget.onChanged();
            if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
              await SyncService.instance.syncAll();
              await _load();
            }
            if (mounted) showAppToast(context, 'Item saved & synced!');
          }

          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.border)),
            title: Text(existing == null ? 'Add New Item (DRAP & AI)' : 'Edit Item', style: const TextStyle(fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // AI Auto-Fill Banner
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.accent.withOpacity(0.4)),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Auto-Fill from Package (AI)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                              Text('Scan box photos or fill by brand name using Gemini AI', style: TextStyle(fontSize: 11.5)),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              FilledButton.icon(
                                onPressed: aiBusy
                                    ? null
                                    : () async {
                                        setD(() { aiBusy = true; aiNote = 'Reading photos with AI…'; });
                                        try {
                                          final imgs = await AiMedia.pickManyJpegBase64(limit: 3);
                                          if (imgs.isEmpty) { setD(() { aiBusy = false; aiNote = ''; }); return; }
                                          final r = await SyncService.instance.apiPost('/api/ai-pack', {'images': imgs}, timeout: const Duration(seconds: 60));
                                          if (r['item'] is Map) applyCatalogHit(Map<String, dynamic>.from(r['item'] as Map), setD);
                                          setD(() { aiNote = 'Auto-filled from photo! Verify details before saving.'; });
                                        } catch (e) {
                                          setD(() { aiNote = e.toString().replaceFirst('Exception: ', ''); });
                                        } finally {
                                          setD(() => aiBusy = false);
                                        }
                                      },
                                icon: const Icon(Icons.camera_alt_outlined, size: 16),
                                label: const Text('Scan Photos'),
                              ),
                              OutlinedButton.icon(
                                onPressed: aiBusy
                                    ? null
                                    : () async {
                                        final q = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : quickSearchCtrl.text.trim();
                                        if (q.isEmpty) { setD(() => aiNote = 'Type a product name first.'); return; }
                                        setD(() { aiBusy = true; aiNote = 'Looking up "$q" with AI…'; });
                                        try {
                                          final r = await SyncService.instance.apiPost('/api/ai-pack', {'name': q}, timeout: const Duration(seconds: 60));
                                          if (r['item'] is Map) applyCatalogHit(Map<String, dynamic>.from(r['item'] as Map), setD);
                                          setD(() { aiNote = 'Auto-filled by name! Verify pack size & GTIN.'; });
                                        } catch (e) {
                                          setD(() { aiNote = e.toString().replaceFirst('Exception: ', ''); });
                                        } finally {
                                          setD(() => aiBusy = false);
                                        }
                                      },
                                icon: const Icon(Icons.auto_awesome, size: 16),
                                label: const Text('Fill by Name'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (aiNote.isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text(aiNote, style: const TextStyle(fontSize: 12, color: AppColors.warn))),

                    // Quick-copy from DRAP / Shared Catalog
                    const SizedBox(height: 10),
                    TextField(
                      controller: quickSearchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Quick-copy from DRAP / shared catalog',
                        hintText: 'Type medicine name (e.g. Tramadol, Panadol, Risek)…',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                      onChanged: (v) {
                        debounce?.cancel();
                        final q = v.trim();
                        if (q.length < 2) {
                          setD(() { hits = []; googleItems = []; googleNote = ''; });
                          return;
                        }
                        debounce = Timer(const Duration(milliseconds: 280), () async {
                          if (SyncService.instance.offlineDemo) return;
                          try {
                            final r = await SyncService.instance.apiGet('/api/suggest?q=${Uri.encodeQueryComponent(q)}');
                            if (quickSearchCtrl.text.trim() == q) {
                              setD(() => hits = ((r['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
                            }
                          } catch (_) {}
                        });
                      },
                    ),
                    if (quickSearchCtrl.text.trim().length >= 3) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: aiBusy
                                ? null
                                : () async {
                                    final q = quickSearchCtrl.text.trim();
                                    setD(() { aiBusy = true; aiNote = 'Searching with AI…'; });
                                    try {
                                      final r = await SyncService.instance.apiPost('/api/ai-suggest', {'q': q, 'force': hits.isNotEmpty}, timeout: const Duration(seconds: 45));
                                      final items = ((r['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
                                      setD(() {
                                        hits = [...hits, ...items];
                                        aiNote = items.isEmpty ? 'AI found no sure match.' : 'Added ${items.length} AI suggestion(s). Verify against the pack.';
                                      });
                                    } catch (e) {
                                      setD(() => aiNote = e.toString().replaceFirst('Exception: ', ''));
                                    } finally {
                                      setD(() => aiBusy = false);
                                    }
                                  },
                            icon: const Icon(Icons.auto_awesome, size: 15),
                            label: Text(hits.isNotEmpty ? 'Not listed? Search with AI' : 'Search with AI'),
                          ),
                          OutlinedButton.icon(
                            onPressed: googleBusy
                                ? null
                                : () async {
                                    final q = quickSearchCtrl.text.trim();
                                    setD(() { googleBusy = true; googleNote = 'Searching Google…'; googleItems = []; googleSources = []; });
                                    try {
                                      final r = await SyncService.instance.apiPost('/api/google-search', {'q': q}, timeout: const Duration(seconds: 50));
                                      setD(() {
                                        googleItems = ((r['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
                                        googleSources = ((r['sources'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
                                        googleNote = googleItems.isEmpty ? 'No confirmed match. Check sources below.' : '';
                                      });
                                    } catch (e) {
                                      setD(() => googleNote = e.toString().replaceFirst('Exception: ', ''));
                                    } finally {
                                      setD(() => googleBusy = false);
                                    }
                                  },
                            icon: const Icon(Icons.public, size: 15),
                            label: Text(googleBusy ? 'Searching…' : 'Search Google'),
                          ),
                        ],
                      ),
                    ],
                    if (hits.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 190),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final h in hits)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5))),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    InkWell(
                                      onTap: () => applyCatalogHit(h, setD),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${h['name']} ${h['strength'] ?? ''}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                          Text([h['generic_name'], h['manufacturer'], h['dosage_form']].where((x) => (x ?? '').toString().isNotEmpty).join(', '), style: const TextStyle(fontSize: 11)),
                                          Wrap(spacing: 8, children: [
                                            if ((h['drap_reg_no'] ?? '').toString().isNotEmpty) Text('DRAP reg. ${h['drap_reg_no']}', style: const TextStyle(fontSize: 11, color: AppColors.accent)),
                                            if ((h['gtin'] ?? '').toString().isNotEmpty) Text('GTIN: ${h['gtin']}', style: const TextStyle(fontSize: 11, color: AppColors.ok, fontWeight: FontWeight.bold)),
                                            if (h['ai'] == true || h['saved'] == true) const Text('AI result — check pack', style: TextStyle(fontSize: 10.5, color: AppColors.warn)),
                                          ]),
                                        ],
                                      ),
                                    ),
                                    if (h['gtins'] is List && (h['gtins'] as List).length > 1)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Wrap(
                                          spacing: 5,
                                          runSpacing: 4,
                                          children: [
                                            for (final gp in (h['gtins'] as List).whereType<Map>())
                                              ActionChip(
                                                visualDensity: VisualDensity.compact,
                                                label: Text('Pack GTIN: ${gp['gtin']}', style: const TextStyle(fontSize: 10.5, color: AppColors.ok)),
                                                onPressed: () => applyCatalogHit({...h, 'gtin': gp['gtin']}, setD),
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (googleNote.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(googleNote, style: const TextStyle(fontSize: 11.5, color: AppColors.warn))),
                    if (googleItems.isNotEmpty || googleSources.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      for (final gh in googleItems)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          title: Text('${gh['name']} ${gh['strength'] ?? ''}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                          subtitle: Text([gh['generic_name'], gh['manufacturer'], gh['dosage_form']].where((x) => (x ?? '').toString().isNotEmpty).join(', '), style: const TextStyle(fontSize: 11)),
                          trailing: const Text('Use', style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.bold)),
                          onTap: () => applyCatalogHit(gh, setD),
                        ),
                      if (googleSources.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final gs in googleSources.take(5))
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text((gs['title'] ?? 'Source').toString(), style: const TextStyle(fontSize: 10.5)),
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: (gs['url'] ?? '').toString()));
                                  if (mounted) showAppToast(context, 'Source URL copied!');
                                },
                              ),
                          ],
                        ),
                    ],

                    const Divider(height: 22),
                    Row(children: [
                      Expanded(child: TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Brand / Product Name *'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: strCtrl, decoration: const InputDecoration(labelText: 'Strength / Size'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: genCtrl, decoration: const InputDecoration(labelText: 'Generic Name'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: mfrCtrl, decoration: const InputDecoration(labelText: 'Company / Mfr'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _kItemTypes.contains(dosageForm) ? dosageForm : 'General item',
                          decoration: const InputDecoration(labelText: 'Item Type'),
                          items: _kItemTypes.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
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
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: classifyBusy
                              ? null
                              : () async {
                                  setD(() { classifyBusy = true; classifyNote = ''; });
                                  try {
                                    final r = await SyncService.instance.apiPost('/api/ai-classify', {
                                      'name': nameCtrl.text.trim(),
                                      'generic_name': genCtrl.text.trim(),
                                      'strength': strCtrl.text.trim(),
                                    });
                                    if (r['known'] != true) {
                                      setD(() => classifyNote = 'AI does not know this medicine. Tick boxes manually.');
                                    } else {
                                      var n = 0;
                                      setD(() {
                                        if (r['needs_rx'] == true) { rx = true; n++; }
                                        if (r['is_schedule_b'] == true) { schB = true; n++; }
                                        if (r['is_schedule_d'] == true) { schD = true; n++; }
                                        if (r['is_schedule_e'] == true) { schE = true; n++; }
                                        if (r['is_schedule_g'] == true) { schG = true; n++; }
                                        classifyNote = '${n > 0 ? 'AI ticked $n box(es). ' : 'AI thinks it is OTC. '}${r['reason'] ?? ''} Verify before saving.';
                                      });
                                    }
                                  } catch (e) {
                                    setD(() => classifyNote = e.toString().replaceFirst('Exception: ', ''));
                                  } finally {
                                    setD(() => classifyBusy = false);
                                  }
                                },
                          icon: const Icon(Icons.policy_outlined, size: 16),
                          label: Text(classifyBusy ? 'Asking AI…' : 'AI: check Rx & schedule'),
                        ),
                        FilterChip(label: const Text('Sch B'), selected: schB, onSelected: (v) => setD(() => schB = v)),
                        FilterChip(label: const Text('Sch D'), selected: schD, onSelected: (v) => setD(() => schD = v)),
                        FilterChip(label: const Text('Sch E'), selected: schE, onSelected: (v) => setD(() => schE = v)),
                        FilterChip(label: const Text('Sch G'), selected: schG, onSelected: (v) => setD(() => schG = v)),
                        FilterChip(label: const Text('Cold'), selected: cold, onSelected: (v) => setD(() => cold = v)),
                        FilterChip(label: const Text('Rx'), selected: rx, onSelected: (v) => setD(() => rx = v)),
                      ],
                    ),
                    if (classifyNote.isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text(classifyNote, style: const TextStyle(fontSize: 12, color: AppColors.warn))),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              if (existing == null)
                OutlinedButton(
                  onPressed: () => saveItem(addNext: true),
                  child: const Text('Save & Add Next'),
                ),
              FilledButton(
                onPressed: () => saveItem(addNext: false),
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                child: Text(existing == null ? 'Save Item' : 'Update Product', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
    debounce?.cancel();
    if (reopenAfter && mounted) _openItemForm();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(children: [
            Expanded(child: TextField(controller: _searchCtrl, onChanged: (_) => _load(), decoration: const InputDecoration(hintText: 'Search name, generic, GTIN, rack, batch, company…', prefixIcon: Icon(Icons.search), isDense: true))),
            const SizedBox(width: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Items')),
                  ButtonSegment(value: 1, label: Text('Adj Log')),
                  ButtonSegment(value: 2, icon: Icon(Icons.auto_awesome, size: 15), label: Text('Ask AI')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
            if (_tab == 0) ...[
              const SizedBox(width: 8),
              IconButton.outlined(tooltip: 'Export CSV', onPressed: list.isEmpty ? null : _exportCsv, icon: const Icon(Icons.download, size: 18)),
              const SizedBox(width: 6),
              FilledButton.icon(onPressed: () => _openItemForm(), icon: const Icon(Icons.add, size: 18), label: const Text('Add Item'), style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320))),
            ],
          ]),
        ),
        if (_tab == 0)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in const [
                  ('ALL', 'All'),
                  ('LOW', 'Low'),
                  ('OUT', 'Out'),
                  ('EXPIRING', 'Expiring ≤90d'),
                  ('RECALLED', 'Recalled'),
                  ('CTRL', 'Controlled'),
                  ('COLD', 'Cold Chain'),
                  ('PENDING', 'Unsynced'),
                ])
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
                        final gtin = (m['gtin'] ?? '').toString();
                        final drap = (m['drap_reg_no'] ?? '').toString();
                        final quar = (m['is_quarantined'] ?? 0) == 1;
                        final cost = (m['cost'] as num?)?.toDouble() ?? 0;
                        final mrp = (m['mrp'] as num?)?.toDouble() ?? 0;
                        final margin = (mrp > 0 && cost > 0) ? ((mrp - cost) / mrp) * 100 : 0.0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Wrap(spacing: 6, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                              if ((m['rack'] ?? '').toString().isNotEmpty) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.16), borderRadius: BorderRadius.circular(6)), child: Text('Rack ${m['rack']}', style: const TextStyle(fontSize: 10, color: AppColors.warn, fontWeight: FontWeight.bold))),
                              if (quar) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.2), borderRadius: BorderRadius.circular(6)), child: const Text('RECALLED', style: TextStyle(fontSize: 10, color: AppColors.bad, fontWeight: FontWeight.bold))),
                              if ((m['requires_cold_chain'] ?? 0) == 1) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.accent.withOpacity(0.18), borderRadius: BorderRadius.circular(6)), child: const Text('COLD', style: TextStyle(fontSize: 10, color: AppColors.accent, fontWeight: FontWeight.bold))),
                              for (final sc in const ['b', 'd', 'e', 'g'])
                                if ((m['is_schedule_$sc'] ?? 0) == 1)
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.18), borderRadius: BorderRadius.circular(5)), child: Text('Sch ${sc.toUpperCase()}', style: const TextStyle(fontSize: 9.5, color: AppColors.warn, fontWeight: FontWeight.bold))),
                            ]),
                            subtitle: Text(
                              [
                                '${m['generic_name']}',
                                '${m['manufacturer'] ?? ''}',
                                'Batch ${m['fefo_batch'] ?? '—'} (${m['fefo_expiry'] ?? '—'})',
                                if (drap.isNotEmpty) 'DRAP $drap',
                                if (gtin.isNotEmpty) 'GTIN $gtin',
                                if (cost > 0) 'Cost Rs.${cost.toStringAsFixed(0)} (${margin.toStringAsFixed(0)}%)',
                              ].where((x) => x.trim().isNotEmpty).join(' • '),
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                  Text('Rs. ${m['mrp']}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.bold, fontSize: 12.5)),
                                  Text('$stock ${m['base_unit']}', style: TextStyle(fontSize: 11, color: stock <= 0 ? AppColors.bad : AppColors.ok, fontWeight: FontWeight.w600)),
                                ]),
                                IconButton(tooltip: 'Adjust Stock', onPressed: () => _adjustStockDialog(m), icon: const Icon(Icons.tune, size: 19, color: AppColors.warn)),
                                if (gtin.isNotEmpty) IconButton(tooltip: 'Barcode Labels', onPressed: () => _showBarcodeModal(m), icon: const Icon(Icons.qr_code_2, color: AppColors.ok)),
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
                                      final mid = m['id'] as int;
                                      await LocalDb.instance.deleteLocalMedicine(mid);
                                      await _load();
                                      await widget.onChanged();
                                      if (!SyncService.instance.offlineDemo && mid > 0) {
                                        await SyncService.instance.queueMutation(
                                          endpoint: '/api/medicines/delete',
                                          kind: 'ITEM_DEL',
                                          summary: 'Remove item: ${m['name']}',
                                          payload: {'id': mid},
                                        );
                                        await _load();
                                        await widget.onChanged();
                                      }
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
              : _tab == 1
                  ? (_adjustments.isEmpty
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
                        ))
                  : _buildAskAiTab(),
        ),
      ],
    );
  }

  Widget _buildAskAiTab() {
    const prompts = [
      'What are my top selling medicines in the last 30 days?',
      'Which items are low in stock and need reordering?',
      'Which batches are expiring in the next 90 days?',
      'Summarize my expenses and total udhar.',
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in prompts)
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome, size: 14, color: AppColors.accent),
                  label: Text(p, style: const TextStyle(fontSize: 11.5)),
                  onPressed: _askBusy ? null : () => _askAi(p),
                ),
            ],
          ),
        ),
        Expanded(
          child: _aiChat.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Ask Gemini AI about your sales, top medicines, low stock, expiring batches, expenses, or Udhar.', textAlign: TextAlign.center)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _aiChat.length,
                  itemBuilder: (_, i) {
                    final m = _aiChat[i];
                    final isUser = m['role'] == 'user';
                    final isErr = m['role'] == 'err';
                    return Align(
                      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        constraints: const BoxConstraints(maxWidth: 640),
                        decoration: BoxDecoration(
                          color: isUser ? AppColors.accent.withOpacity(0.18) : (isErr ? AppColors.bad.withOpacity(0.15) : AppColors.surface),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isErr ? AppColors.bad.withOpacity(0.4) : AppColors.border),
                        ),
                        child: SelectableText(m['text'] ?? '', style: TextStyle(color: isErr ? AppColors.bad : null, height: 1.4)),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _askCtrl,
                  decoration: const InputDecoration(hintText: 'Ask AI about your pharmacy…', prefixIcon: Icon(Icons.auto_awesome)),
                  onSubmitted: (_) => _askAi(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _askBusy ? null : () => _askAi(),
                icon: _askBusy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send, size: 17),
                label: const Text('Ask'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
