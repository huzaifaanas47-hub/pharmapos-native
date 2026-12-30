import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../utils/ai_media.dart';
import '../utils/barcode_util.dart';

const List<String> _kDosageForms = [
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

bool _isStripForm(String form) {
  final f = form.toLowerCase();
  return f == 'tablet' || f == 'capsule' || f == 'softgel' || f == 'lozenge' || f == 'sachet';
}

String _baseUnitFor(String form) {
  final f = form.toLowerCase();
  if (f == 'tablet' || f == 'capsule') return form;
  if (f == 'syrup' || f == 'suspension' || f == 'drops' || f == 'infusion') return 'Bottle';
  if (f == 'cream' || f == 'ointment' || f == 'gel') return 'Tube';
  if (f == 'injection') return 'Vial';
  if (f == 'sachet') return 'Sachet';
  return 'Piece';
}

class _NewMedDraft {
  final nameCtrl = TextEditingController();
  final genericCtrl = TextEditingController();
  final strengthCtrl = TextEditingController();
  final mfrCtrl = TextEditingController();
  final drapCtrl = TextEditingController();
  final gtinCtrl = TextEditingController();
  final taxCtrl = TextEditingController(text: '0');
  final upsCtrl = TextEditingController(text: '10');
  final spbCtrl = TextEditingController(text: '1');
  String dosageForm = 'Tablet';
  bool schB = false, schD = false, schE = false, schG = false, cold = false, rx = false;
  bool aiBusy = false;
  String aiNote = '';
  String error = '';
}

class _RecLine {
  Map<String, dynamic>? med;
  final searchCtrl = TextEditingController();
  final rackCtrl = TextEditingController();
  final batchCtrl = TextEditingController(text: 'B-${DateFormat('yyyyMM').format(DateTime.now())}');
  final expCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 365))));
  final upsCtrl = TextEditingController(text: '1');
  final spbCtrl = TextEditingController(text: '1');
  final boxesCtrl = TextEditingController(text: '1');
  final stripsCtrl = TextEditingController(text: '0');
  final unitsCtrl = TextEditingController(text: '0');
  final costCtrl = TextEditingController();
  final tpCtrl = TextEditingController();
  final mrpCtrl = TextEditingController();
  final serialInputCtrl = TextEditingController();
  bool legacy = true;
  bool legacyConfirmed = false;
  bool fromBill = false;
  String barcode = '';
  String hint = '';
  final List<String> codes = [];
  final List<String> serials = [];
  _NewMedDraft? addDraft;

  String get dosageForm => addDraft?.dosageForm ?? (med?['dosage_form'] ?? 'Tablet').toString();
  bool get isStrip => _isStripForm(dosageForm);
  int get ups => (int.tryParse(upsCtrl.text) ?? (med?['units_per_strip'] as int?) ?? 1).clamp(1, 1000);
  int get spb => (int.tryParse(spbCtrl.text) ?? (med?['strips_per_box'] as int?) ?? 1).clamp(1, 1000);
  int get totalUnits {
    if (!legacy) return codes.length * ups * spb;
    return (int.tryParse(boxesCtrl.text) ?? 0) * ups * spb +
        (isStrip ? (int.tryParse(stripsCtrl.text) ?? 0) * ups : 0) +
        (int.tryParse(unitsCtrl.text) ?? 0);
  }

  double get lineCost {
    final c = double.tryParse(costCtrl.text) ?? 0;
    return (ups * spb) > 0 ? c * totalUnits / (ups * spb) : 0;
  }

  double get marginPct {
    final c = double.tryParse(costCtrl.text) ?? 0;
    final m = double.tryParse(mrpCtrl.text) ?? 0;
    if (m <= 0 || c <= 0) return 0;
    return ((m - c) / m) * 100;
  }

  void applyMed(Map<String, dynamic> m) {
    med = m;
    addDraft = null;
    searchCtrl.text = '${m['name'] ?? ''} ${m['strength'] ?? ''}'.trim();
    rackCtrl.text = (m['rack'] ?? '').toString();
    final form = (m['dosage_form'] ?? 'Tablet').toString();
    upsCtrl.text = (_isStripForm(form) ? ((m['units_per_strip'] as int?) ?? 1) : 1).toString();
    spbCtrl.text = ((m['strips_per_box'] as int?) ?? 1).toString();
    final cost = (m['cost'] as num?)?.toDouble() ?? 0;
    final mrp = (m['mrp'] as num?)?.toDouble() ?? 0;
    if (costCtrl.text.isEmpty && cost > 0) costCtrl.text = cost.toStringAsFixed(2);
    if (tpCtrl.text.isEmpty && cost > 0) tpCtrl.text = cost.toStringAsFixed(2);
    if (mrpCtrl.text.isEmpty && mrp > 0) mrpCtrl.text = mrp.toStringAsFixed(2);
    if ((m['gtin'] ?? '').toString().isNotEmpty) barcode = (m['gtin'] ?? '').toString();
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
  final _scanCtrl = TextEditingController();
  List<Map<String, dynamic>> _meds = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _queue = [];
  final List<_RecLine> _lines = [_RecLine()];
  int _activeIdx = 0;
  String _licenseType = 'FORM_9_PHARMACY';
  bool _busy = false;
  String _bannerError = '';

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
    final m = await LocalDb.instance.getMedicines();
    final su = await LocalDb.instance.getSuppliers();
    final q = await LocalDb.instance.getReceivingQueue();
    final st = await LocalDb.instance.getStoreSettings();
    if (mounted) {
      setState(() {
        _meds = m;
        _suppliers = su;
        _queue = q;
        _licenseType = (st['license_type'] ?? 'FORM_9_PHARMACY').toString();
      });
    }
  }

  double get _invoiceTotal => _lines.fold<double>(0, (s, l) => s + l.lineCost);

  bool _isForm10Blocked(_RecLine l) =>
      _licenseType == 'FORM_10_MEDICAL_STORE' && ((l.med?['is_schedule_g'] ?? 0) == 1 || l.addDraft?.schG == true);

  void _addLine() {
    setState(() {
      _lines.add(_RecLine());
      _activeIdx = _lines.length - 1;
    });
  }

  String _normalize(String v) => v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  String _parseExpiry(String raw) {
    final m = RegExp(r'^(\d{4})-(\d\d)(?:-(\d\d))?$').firstMatch(raw.trim());
    if (m == null) return '';
    if (m.group(3) != null) return m.group(0)!;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final lastDay = DateTime(y, mo + 1, 0).day;
    return '${m.group(1)}-${m.group(2)}-${lastDay.toString().padLeft(2, '0')}';
  }

  void _startNewMed(_RecLine line, {String initialName = '', Map<String, dynamic>? seed}) {
    final d = _NewMedDraft();
    d.nameCtrl.text = (seed?['name'] ?? initialName).toString();
    d.genericCtrl.text = (seed?['generic_name'] ?? '').toString();
    d.strengthCtrl.text = (seed?['strength'] ?? '').toString();
    d.mfrCtrl.text = (seed?['manufacturer'] ?? '').toString();
    d.drapCtrl.text = (seed?['drap_reg_no'] ?? '').toString();
    d.gtinCtrl.text = (seed?['gtin'] ?? (line.serials.isNotEmpty ? line.serials.first.split('/').first : line.barcode)).toString();
    final df = (seed?['dosage_form'] ?? 'Tablet').toString();
    d.dosageForm = _kDosageForms.contains(df) ? df : 'Tablet';
    final ups = int.tryParse((seed?['units_per_strip'] ?? '').toString()) ?? 10;
    final spb = int.tryParse((seed?['strips_per_box'] ?? '').toString()) ?? 1;
    d.upsCtrl.text = (_isStripForm(d.dosageForm) ? ups.clamp(1, 1000) : 1).toString();
    d.spbCtrl.text = spb.clamp(1, 1000).toString();
    line.upsCtrl.text = d.upsCtrl.text;
    line.spbCtrl.text = d.spbCtrl.text;
    line.med = null;
    line.addDraft = d;
  }

  Future<void> _openMedicinePicker(_RecLine line) async {
    final qCtrl = TextEditingController(text: line.searchCtrl.text);
    List<Map<String, dynamic>> remoteHits = [];
    var remoteLoading = false;
    Timer? debounce;

    Future<void> queryRemote(String q, StateSetter setD) async {
      final term = q.trim();
      if (term.length < 2 || SyncService.instance.offlineDemo) {
        remoteHits = [];
        remoteLoading = false;
        setD(() {});
        return;
      }
      setD(() => remoteLoading = true);
      try {
        final r = await SyncService.instance.apiGet('/api/suggest?q=${Uri.encodeQueryComponent(term)}');
        remoteHits = ((r['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      } catch (_) {
        remoteHits = [];
      }
      remoteLoading = false;
      if (qCtrl.text.trim() == term) setD(() {});
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final q = qCtrl.text.trim().toLowerCase();
          final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
          final localMatches = _meds.where((m) {
            if (words.isEmpty) return true;
            final hay = '${m['name']} ${m['generic_name']} ${m['strength']} ${m['manufacturer']} ${m['gtin']} ${m['drap_reg_no']} ${m['rack']}'.toLowerCase();
            return words.every((w) => hay.contains(w));
          }).take(40).toList();

          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: const Text('Search Medicine / DRAP Catalog', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 560,
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: qCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Name, generic, strength, DRAP reg # or scan GTIN…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: remoteLoading
                          ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                          : null,
                    ),
                    onChanged: (v) {
                      setD(() {});
                      debounce?.cancel();
                      debounce = Timer(const Duration(milliseconds: 300), () => queryRemote(v, setD));
                    },
                    onSubmitted: (v) {
                      final trimmed = v.trim();
                      if (RegExp(r'^\d{8,14}$|\(01\)|^01\d{14}').hasMatch(trimmed)) {
                        Navigator.pop(ctx);
                        _handleBarcodeScan(trimmed, targetLine: line);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        if (localMatches.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('Your Store Inventory (${localMatches.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.accent)),
                          ),
                          for (final m in localMatches)
                            Card(
                              margin: const EdgeInsets.only(bottom: 5),
                              child: ListTile(
                                dense: true,
                                title: Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text([
                                  if ((m['generic_name'] ?? '').toString().isNotEmpty) m['generic_name'].toString(),
                                  if ((m['manufacturer'] ?? '').toString().isNotEmpty) m['manufacturer'].toString(),
                                  'Stk: ${m['stock']}',
                                  if ((m['gtin'] ?? '').toString().isNotEmpty) 'GTIN: ${m['gtin']}',
                                  if ((m['drap_reg_no'] ?? '').toString().isNotEmpty) 'DRAP: ${m['drap_reg_no']}',
                                ].join(' • '), style: const TextStyle(fontSize: 11)),
                                trailing: Text('Rs. ${m['mrp']}', style: const TextStyle(color: AppColors.ok, fontWeight: FontWeight.bold, fontSize: 12)),
                                onTap: () {
                                  setState(() => line.applyMed(m));
                                  Navigator.pop(ctx);
                                },
                              ),
                            ),
                        ],
                        if (remoteHits.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(0, 8, 0, 4),
                            child: Text('DRAP / Shared Catalog (adds new item)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.ok)),
                          ),
                          for (final h in remoteHits)
                            Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    InkWell(
                                      onTap: () {
                                        setState(() {
                                          _startNewMed(line, seed: h);
                                          line.hint = 'Pre-filled from DRAP/Catalog. Review details & tap Save medicine.';
                                        });
                                        Navigator.pop(ctx);
                                      },
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${h['name']} ${h['strength'] ?? ''}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                          Text([h['generic_name'], h['manufacturer'], h['dosage_form']].where((x) => (x ?? '').toString().isNotEmpty).join(', '), style: const TextStyle(fontSize: 11.5)),
                                          Wrap(spacing: 8, children: [
                                            if ((h['drap_reg_no'] ?? '').toString().isNotEmpty)
                                              Text('DRAP reg. ${h['drap_reg_no']}', style: const TextStyle(fontSize: 11, color: AppColors.accent)),
                                            if ((h['gtin'] ?? '').toString().isNotEmpty)
                                              Text('GTIN: ${h['gtin']}', style: const TextStyle(fontSize: 11, color: AppColors.ok, fontWeight: FontWeight.bold)),
                                          ]),
                                        ],
                                      ),
                                    ),
                                    if (h['gtins'] is List && (h['gtins'] as List).length > 1) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          for (final gp in (h['gtins'] as List).whereType<Map>())
                                            ActionChip(
                                              visualDensity: VisualDensity.compact,
                                              label: Text('Pack GTIN: ${gp['gtin']}', style: const TextStyle(fontSize: 10.5, color: AppColors.ok)),
                                              onPressed: () {
                                                setState(() {
                                                  _startNewMed(line, seed: {...h, 'gtin': gp['gtin']});
                                                  line.hint = 'Pre-filled with Pack GTIN ${gp['gtin']}. Check details & save.';
                                                });
                                                Navigator.pop(ctx);
                                              },
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  setState(() => _startNewMed(line, initialName: qCtrl.text.trim()));
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.add),
                label: const Text('Add New Medicine'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
    debounce?.cancel();
  }

  Future<void> _handleBarcodeScan(String raw, {_RecLine? targetLine}) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    _scanCtrl.clear();
    setState(() => _bannerError = '');

    // Offline fallback: match by local GTIN
    if (SyncService.instance.offlineDemo) {
      final padded = RegExp(r'^\d{8,14}$').hasMatch(code) ? code.padLeft(14, '0') : code;
      final hit = _meds.where((m) => (m['gtin'] ?? '').toString() == padded || (m['gtin'] ?? '').toString() == code).toList();
      final line = targetLine ?? _lines[_activeIdx];
      if (hit.isNotEmpty) {
        setState(() {
          line.applyMed(hit.first);
          line.barcode = padded;
          line.legacy = true;
          line.hint = 'Matched locally by barcode.';
        });
      } else {
        setState(() {
          line.barcode = padded;
          _startNewMed(line, seed: {'gtin': padded});
          line.hint = 'New barcode $padded — enter medicine details and save.';
        });
      }
      return;
    }

    setState(() => _busy = true);
    try {
      final r = await SyncService.instance.apiGet('/api/scan?code=${Uri.encodeQueryComponent(code)}');
      final parsed = Map<String, dynamic>.from((r['parsed'] as Map?) ?? {});
      final gtin = (parsed['gtin'] ?? '').toString();
      final serial = (parsed['serial'] ?? '').toString();
      final batch = (parsed['batch'] ?? '').toString();
      final expiry = (parsed['expiry'] ?? '').toString();
      final medId = int.tryParse((r['medicine_id'] ?? '').toString());
      final cat = r['catalog'] is Map ? Map<String, dynamic>.from(r['catalog'] as Map) : null;
      final matchId = medId ?? int.tryParse((cat?['match_id'] ?? '').toString());

      final line = targetLine ?? _lines[_activeIdx];

      if (serial.isNotEmpty) {
        final pair = '$gtin/$serial';
        if (_lines.any((l) => l.serials.contains(pair))) {
          setState(() => _bannerError = 'Serial $serial is already scanned.');
          return;
        }
        if (r['unit'] != null) {
          setState(() => _bannerError = 'Serial $serial is already on record. Do not accept without checking.');
          return;
        }
        line.legacy = false;
        line.codes.add(code);
        line.serials.add(pair);
      } else {
        line.legacy = true;
        if (!line.fromBill) {
          final curBoxes = int.tryParse(line.boxesCtrl.text) ?? 0;
          if (line.med != null && line.barcode == gtin) {
            line.boxesCtrl.text = (curBoxes + 1).toString();
          }
        }
      }

      if (gtin.isNotEmpty) line.barcode = gtin;
      if (batch.isNotEmpty) line.batchCtrl.text = batch;
      if (expiry.isNotEmpty) line.expCtrl.text = expiry;

      if (matchId != null && line.med == null) {
        final hit = _meds.where((m) => m['id'] == matchId).toList();
        if (hit.isNotEmpty) {
          line.applyMed(hit.first);
          if (cat != null) line.hint = 'Matched from DRAP catalog${cat['pack'] != null ? ' (Pack: ${cat['pack']})' : ''}.';
        }
      } else if (cat != null && line.med == null && line.addDraft == null) {
        _startNewMed(line, seed: {...cat, 'gtin': gtin.isNotEmpty ? gtin : (cat['gtin'] ?? '')});
        line.hint = 'Auto-filled from DRAP catalog${cat['pack'] != null ? ' (Pack: ${cat['pack']})' : ''}. Confirm details & tap Save medicine.';
      } else if (line.med == null && line.addDraft == null) {
        line.hint = 'New GTIN $gtin — search or add this medicine on the line.';
      }
      setState(() {});
      if (mounted) showAppToast(context, 'Scanned ${gtin.isNotEmpty ? gtin : code}');
    } catch (e) {
      setState(() => _bannerError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _aiScanBill() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _bannerError = '';
    });
    try {
      final b64 = await AiMedia.pickOneJpegBase64(maxDim: 1600, quality: 72);
      if (b64 == null) {
        setState(() => _busy = false);
        return;
      }
      final r = await SyncService.instance.apiPost('/api/ai-scan', {'image': b64}, timeout: const Duration(seconds: 60));
      final bill = Map<String, dynamic>.from((r['bill'] as Map?) ?? {});
      if (_supCtrl.text.trim().isEmpty && (bill['supplier'] ?? '').toString().isNotEmpty) {
        _supCtrl.text = bill['supplier'].toString();
        final matchSup = _suppliers.where((s) => s['name'].toString().toLowerCase() == _supCtrl.text.trim().toLowerCase()).toList();
        if (matchSup.isNotEmpty) {
          _licCtrl.text = matchSup.first['drug_license_no'].toString();
          _addrCtrl.text = matchSup.first['address'].toString();
        }
      }
      if (_invCtrl.text.trim().isEmpty && (bill['invoice_no'] ?? '').toString().isNotEmpty) {
        _invCtrl.text = bill['invoice_no'].toString();
      }
      final parsedDate = _parseExpiry((bill['date'] ?? '').toString());
      if (parsedDate.length == 10) _dateCtrl.text = parsedDate;

      final items = ((bill['items'] as List?) ?? []).whereType<Map>().take(40).toList();
      if (items.isNotEmpty) {
        _lines.removeWhere((l) => l.med == null && l.addDraft == null && l.serials.isEmpty && l.hint.isEmpty);
        for (final raw in items) {
          final it = Map<String, dynamic>.from(raw);
          final line = _RecLine();
          final itName = '${it['name'] ?? ''} ${it['strength'] ?? ''}'.trim();
          final targetNorm = _normalize(itName);
          final exact = _meds.where((m) => _normalize('${m['name']}${m['strength']}') == targetNorm || _normalize('${m['name']}') == targetNorm).toList();
          if (exact.length == 1) line.applyMed(exact.first);
          if ((it['batch'] ?? '').toString().isNotEmpty) line.batchCtrl.text = it['batch'].toString();
          final exp = _parseExpiry((it['expiry'] ?? '').toString());
          if (exp.isNotEmpty) line.expCtrl.text = exp;
          final boxes = int.tryParse((it['boxes'] ?? '0').toString()) ?? 0;
          if (boxes > 0) {
            line.boxesCtrl.text = boxes.toString();
            line.fromBill = true;
          }
          final pr = double.tryParse((it['purchase_rate'] ?? '0').toString()) ?? 0;
          final tp = double.tryParse((it['trade_price'] ?? '0').toString()) ?? 0;
          final mrp = double.tryParse((it['mrp'] ?? '0').toString()) ?? 0;
          if (pr > 0) line.costCtrl.text = pr.toStringAsFixed(2);
          if (tp > 0) line.tpCtrl.text = tp.toStringAsFixed(2);
          if (mrp > 0) line.mrpCtrl.text = mrp.toStringAsFixed(2);
          line.hint = 'On the bill: $itName, ${boxes > 0 ? boxes : '?'} boxes';
          if (line.med == null) {
            _startNewMed(line, seed: {'name': it['name'] ?? '', 'strength': it['strength'] ?? ''});
          }
          _lines.add(line);
        }
      }
      _activeIdx = 0;
      if (mounted) showAppToast(context, 'Bill read! Check every line against the paper before saving.');
    } catch (e) {
      setState(() => _bannerError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _aiScanBox(_RecLine line) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _bannerError = '';
    });
    try {
      final b64List = await AiMedia.pickManyJpegBase64(limit: 3, maxDim: 1600, quality: 78);
      if (b64List.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      final r = await SyncService.instance.apiPost('/api/ai-pack', {'images': b64List}, timeout: const Duration(seconds: 60));
      final item = Map<String, dynamic>.from((r['item'] as Map?) ?? {});
      final name = (item['name'] ?? '').toString().trim();
      final strength = (item['strength'] ?? '').toString().trim();
      final normTarget = _normalize('$name$strength');
      final exact = normTarget.isEmpty
          ? <Map<String, dynamic>>[]
          : _meds.where((m) => _normalize('${m['name']}${m['strength']}') == normTarget || _normalize('${m['name']}') == normTarget).toList();
      if (exact.length == 1 && line.med == null) {
        line.applyMed(exact.first);
      } else if (line.med == null) {
        _startNewMed(line, seed: item);
        if (line.addDraft != null) {
          line.addDraft!.rx = item['needs_rx'] == true;
          line.addDraft!.schB = item['is_schedule_b'] == true;
          line.addDraft!.schD = item['is_schedule_d'] == true;
          line.addDraft!.schE = item['is_schedule_e'] == true;
          line.addDraft!.schG = item['is_schedule_g'] == true;
          line.addDraft!.cold = item['requires_cold_chain'] == true;
        }
      }
      final batch = (item['batch'] ?? '').toString().trim();
      final exp = _parseExpiry((item['expiry'] ?? '').toString());
      final mrp = double.tryParse((item['mrp'] ?? '0').toString()) ?? 0;
      if (batch.isNotEmpty) line.batchCtrl.text = batch;
      if (exp.isNotEmpty) line.expCtrl.text = exp;
      if (mrp > 0) line.mrpCtrl.text = mrp.toStringAsFixed(2);
      line.hint = 'Read from box photo: $name $strength. Verify pack size, batch, expiry & MRP.';
      setState(() {});
      if (mounted) showAppToast(context, 'Box scanned with AI!');
    } catch (e) {
      setState(() => _bannerError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _aiClassifyNewMed(_RecLine line) async {
    final d = line.addDraft;
    if (d == null) return;
    setState(() {
      d.aiBusy = true;
      d.aiNote = '';
    });
    try {
      final r = await SyncService.instance.apiPost('/api/ai-classify', {
        'name': d.nameCtrl.text.trim(),
        'generic_name': d.genericCtrl.text.trim(),
        'strength': d.strengthCtrl.text.trim(),
      });
      if (r['known'] != true) {
        d.aiNote = 'AI does not know this medicine. Tick boxes manually.';
      } else {
        var count = 0;
        if (r['needs_rx'] == true) { d.rx = true; count++; }
        if (r['is_schedule_b'] == true) { d.schB = true; count++; }
        if (r['is_schedule_d'] == true) { d.schD = true; count++; }
        if (r['is_schedule_e'] == true) { d.schE = true; count++; }
        if (r['is_schedule_g'] == true) { d.schG = true; count++; }
        d.aiNote = '${count > 0 ? 'AI ticked $count box(es). ' : 'AI thinks it is OTC. '}${r['reason'] ?? ''} Verify before saving.';
      }
    } catch (e) {
      d.aiNote = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => d.aiBusy = false);
    }
  }

  Future<void> _saveNewMedInline(_RecLine line) async {
    final d = line.addDraft;
    if (d == null) return;
    if (d.nameCtrl.text.trim().isEmpty) {
      setState(() => d.error = 'Brand / product name is required.');
      return;
    }
    setState(() {
      d.error = '';
      _busy = true;
    });
    final ups = _isStripForm(d.dosageForm) ? (int.tryParse(d.upsCtrl.text) ?? 1).clamp(1, 1000) : 1;
    final spb = (int.tryParse(d.spbCtrl.text) ?? 1).clamp(1, 1000);
    final payload = {
      'name': d.nameCtrl.text.trim(),
      'generic_name': d.genericCtrl.text.trim().isEmpty ? d.nameCtrl.text.trim() : d.genericCtrl.text.trim(),
      'strength': d.strengthCtrl.text.trim(),
      'manufacturer': d.mfrCtrl.text.trim().isEmpty ? 'General' : d.mfrCtrl.text.trim(),
      'dosage_form': d.dosageForm,
      'base_unit': _baseUnitFor(d.dosageForm),
      'rack': line.rackCtrl.text.trim(),
      'drap_reg_no': d.drapCtrl.text.trim(),
      'gtin': d.gtinCtrl.text.trim(),
      'units_per_strip': ups,
      'strips_per_box': spb,
      'reorder_level': 5,
      'tax_rate': d.taxCtrl.text.trim().isEmpty ? '0' : d.taxCtrl.text.trim(),
      'is_schedule_b': d.schB,
      'is_schedule_d': d.schD,
      'is_schedule_e': d.schE,
      'is_schedule_g': d.schG,
      'requires_cold_chain': d.cold,
      'needs_rx': d.rx,
    };
    try {
      int localId;
      if (!SyncService.instance.offlineDemo) {
        final r = await SyncService.instance.apiPost('/api/medicines', payload);
        final srvId = int.tryParse((r['id'] ?? '').toString()) ?? 0;
        localId = srvId > 0 ? srvId : await LocalDb.instance.saveLocalMedicine(clientUuid: const Uuid().v4(), med: {...payload, 'stock': 0, 'mrp': 0}, apiPayload: payload);
        final medObj = {...payload, 'id': localId, 'gtin': (r['gtin'] ?? d.gtinCtrl.text.trim()).toString(), 'stock': 0, 'mrp': 0, 'cost': 0};
        if (srvId > 0) {
          await SyncService.instance.refreshCatalog();
        }
        await _load();
        setState(() {
          line.applyMed(medObj);
          line.upsCtrl.text = ups.toString();
          line.spbCtrl.text = spb.toString();
          line.hint = 'Medicine saved & attached to line.';
        });
      } else {
        localId = await LocalDb.instance.saveLocalMedicine(clientUuid: const Uuid().v4(), med: {...payload, 'stock': 0, 'mrp': 0}, apiPayload: payload);
        await _load();
        setState(() {
          line.applyMed({...payload, 'id': localId, 'stock': 0, 'mrp': 0, 'cost': 0});
          line.hint = 'Medicine saved locally & attached.';
        });
      }
      await widget.onChanged();
      if (mounted) showAppToast(context, 'Medicine added!');
    } catch (e) {
      setState(() => d.error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive() async {
    final valid = _lines.where((l) => l.med != null && l.totalUnits > 0).toList();
    if (valid.isEmpty) return showAppToast(context, 'Select a medicine and enter quantity on at least 1 line.', isError: true);
    if (valid.any((l) => _isForm10Blocked(l))) {
      return showAppToast(context, 'Blocked: Schedule G cannot be stocked under Form 10 licence.', isError: true);
    }
    if (valid.any((l) => l.legacy && !l.legacyConfirmed)) {
      return showAppToast(context, 'Confirm the LEGACY_EXEMPT checkbox for unscanned stock.', isError: true);
    }

    final uuid = const Uuid().v4();
    final invNo = _invCtrl.text.trim().isEmpty ? 'PUR-${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}' : _invCtrl.text.trim();
    final supName = _supCtrl.text.trim().isEmpty ? 'General Supplier' : _supCtrl.text.trim();

    final payload = {
      'supplier': {
        'name': supName,
        'drug_license_no': _licCtrl.text.trim().isEmpty ? 'N/A' : _licCtrl.text.trim(),
        'address': _addrCtrl.text.trim().isEmpty ? 'Local Market' : _addrCtrl.text.trim(),
      },
      'invoice_no': invNo,
      'purchase_date': _dateCtrl.text.trim(),
      'lines': valid.map((l) {
        final cost = double.tryParse(l.costCtrl.text) ?? 0;
        final tp = double.tryParse(l.tpCtrl.text) ?? cost;
        final mrp = double.tryParse(l.mrpCtrl.text) ?? (tp > 0 ? tp : cost);
        return {
          'medicine_id': l.med!['id'],
          'barcode': l.barcode.isNotEmpty ? l.barcode : (l.med!['gtin'] ?? '').toString(),
          'rack': l.rackCtrl.text.trim(),
          'batch_no': l.batchCtrl.text.trim(),
          'expiry_date': l.expCtrl.text.trim(),
          'units_per_strip': l.ups,
          'strips_per_box': l.spb,
          'purchase_rate': cost.toStringAsFixed(2),
          'trade_price': tp.toStringAsFixed(2),
          'mrp': mrp.toStringAsFixed(2),
          'legacy': l.legacy,
          'legacy_confirmed': l.legacyConfirmed,
          'boxes': int.tryParse(l.boxesCtrl.text) ?? 0,
          'strips': l.isStrip ? (int.tryParse(l.stripsCtrl.text) ?? 0) : 0,
          'units': int.tryParse(l.unitsCtrl.text) ?? 0,
          'codes': l.codes,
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
        ..add(_RecLine());
      _activeIdx = 0;
    });
    await _load();
    await widget.onChanged();
    if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
      await SyncService.instance.syncAll();
      await _load();
    }
    if (mounted) showAppToast(context, 'Received ${valid.length} line(s) & synced!');
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Header + AI Bill Scanner + Barcode Scan Bar
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Stock Receiving', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        Text('Search DRAP catalog, scan GTIN/2D barcodes, or read supplier bills & boxes with AI.', style: TextStyle(fontSize: 12, color: muted)),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _aiScanBill,
                      icon: const Icon(Icons.document_scanner_outlined, size: 18),
                      label: Text(_busy ? 'Reading…' : 'Scan Bill with AI'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _scanCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Scan GTIN / EAN / GS1 2D barcode here & press Enter…',
                          prefixIcon: Icon(Icons.qr_code_scanner),
                          isDense: true,
                        ),
                        onSubmitted: (v) => _handleBarcodeScan(v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _handleBarcodeScan(_scanCtrl.text),
                      icon: const Icon(Icons.search, size: 17),
                      label: const Text('Scan'),
                    ),
                  ],
                ),
                if (_bannerError.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.bad.withOpacity(0.4))),
                    child: Text(_bannerError, style: const TextStyle(color: AppColors.bad, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Step 1: Supplier & Invoice
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('1. Supplier & Invoice', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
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
                  Expanded(child: TextField(controller: _supCtrl, decoration: const InputDecoration(labelText: 'Supplier Name *', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _licCtrl, decoration: const InputDecoration(labelText: 'Drug Licence # *', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'Supplier Address *', isDense: true))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _invCtrl, decoration: const InputDecoration(labelText: 'Purchase Invoice No. *', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Purchase Date (YYYY-MM-DD) *', isDense: true))),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Step 2: Lines
        for (var i = 0; i < _lines.length; i++) _buildLineCard(i, _lines[i], muted),

        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(onPressed: _addLine, icon: const Icon(Icons.add), label: const Text('Add Another Line')),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Total: Rs. ${_invoiceTotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.ok)),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _receive,
                  icon: const Icon(Icons.download_done),
                  label: Text(_busy ? 'Saving…' : 'Receive Stock'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text('Receiving History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
        const SizedBox(height: 6),
        for (final r in _queue)
          Card(
            margin: const EdgeInsets.only(bottom: 7),
            child: ListTile(
              leading: Icon(r['status'] == 'SYNCED' ? Icons.cloud_done : (r['status'] == 'ERROR' ? Icons.error_outline : Icons.cloud_upload_outlined),
                  color: r['status'] == 'SYNCED' ? AppColors.ok : (r['status'] == 'ERROR' ? AppColors.bad : AppColors.warn)),
              title: Text('${r['supplier_name']} • ${r['invoice_no']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              subtitle: Text('${r['purchase_date']} • ${r['status']}${r['error_msg'] != null ? ' • ${r['error_msg']}' : ''}'),
              trailing: Text('Rs. ${((r['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent)),
            ),
          ),
      ],
    );
  }

  Widget _buildLineCard(int i, _RecLine l, Color? muted) {
    final blocked = _isForm10Blocked(l);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: _activeIdx == i ? AppColors.accent : Theme.of(context).dividerColor.withOpacity(0.25), width: _activeIdx == i ? 1.4 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _activeIdx = i),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Line ${i + 1}${l.med != null ? ': ${l.med!['name']}' : ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                      Chip(label: Text('${l.totalUnits} units • Rs. ${l.lineCost.toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, color: AppColors.ok, fontWeight: FontWeight.bold)), visualDensity: VisualDensity.compact),
                      if (l.marginPct > 0)
                        Chip(label: Text('Margin ${l.marginPct.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 11, color: AppColors.accent)), visualDensity: VisualDensity.compact),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => _aiScanBox(l),
                        icon: const Icon(Icons.camera_alt_outlined, size: 16),
                        label: const Text('Scan Box (AI)', style: TextStyle(fontSize: 12)),
                      ),
                      if (_lines.length > 1)
                        IconButton(onPressed: () => setState(() { _lines.removeAt(i); _activeIdx = 0; }), icon: const Icon(Icons.close, color: AppColors.bad, size: 19)),
                    ],
                  ),
                ],
              ),
              if (l.hint.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.warn.withOpacity(0.14), borderRadius: BorderRadius.circular(8)),
                  child: Text(l.hint, style: const TextStyle(fontSize: 12, color: AppColors.warn)),
                ),
              ],
              if (blocked) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.bad.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                  child: const Text('Schedule G: a Form 10 medical store may not stock this medicine.', style: TextStyle(fontSize: 12, color: AppColors.bad, fontWeight: FontWeight.bold)),
                ),
              ],
              const SizedBox(height: 10),

              // Searchable Medicine Picker Button
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _openMedicinePicker(l),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Medicine (click to search store / DRAP catalog) *',
                          prefixIcon: Icon(Icons.search),
                          isDense: true,
                        ),
                        child: Text(
                          l.med != null
                              ? '${l.med!['name']} ${l.med!['strength'] ?? ''}${(l.med!['gtin'] ?? '').toString().isNotEmpty ? ' • GTIN: ${l.med!['gtin']}' : ''}'.trim()
                              : (l.addDraft != null ? 'Creating new medicine below…' : 'Search medicine, generic, DRAP reg # or scan barcode…'),
                          style: TextStyle(color: l.med == null ? muted : null, fontWeight: l.med != null ? FontWeight.w600 : FontWeight.normal),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _startNewMed(l)),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Med'),
                  ),
                ],
              ),

              // Inline New Medicine Card
              if (l.addDraft != null) _buildInlineNewMed(l),

              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: l.rackCtrl, decoration: const InputDecoration(labelText: 'Rack #', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: l.batchCtrl, decoration: const InputDecoration(labelText: 'Batch / Lot # *', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: l.expCtrl, decoration: const InputDecoration(labelText: 'Expiry (YYYY-MM-DD) *', isDense: true))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                if (l.isStrip) ...[
                  Expanded(child: TextField(controller: l.upsCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units/Strip', isDense: true))),
                  const SizedBox(width: 6),
                ],
                Expanded(child: TextField(controller: l.spbCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Strips/Box', isDense: true))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: l.costCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Purchase/Box *', isDense: true))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: l.tpCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Trade Price/Box *', isDense: true))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: l.mrpCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Retail MRP/Box *', isDense: true))),
              ]),
              const SizedBox(height: 10),

              // Legacy vs Serialized Quantity Section
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface.withOpacity(0.5), borderRadius: BorderRadius.circular(10), border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.25))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: l.legacy,
                      title: const Text('Stock without 2D serial barcode (Legacy / pre-9 Oct 2026)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      onChanged: (v) => setState(() {
                        l.legacy = v ?? true;
                        l.codes.clear();
                        l.serials.clear();
                      }),
                    ),
                    if (l.legacy) ...[
                      Row(children: [
                        Expanded(child: TextField(controller: l.boxesCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boxes', isDense: true))),
                        if (l.isStrip) ...[
                          const SizedBox(width: 8),
                          Expanded(child: TextField(controller: l.stripsCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Loose Strips', isDense: true))),
                        ],
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: l.unitsCtrl, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Loose Units', isDense: true))),
                      ]),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: l.legacyConfirmed,
                        title: const Text('Confirm tagged as LEGACY_EXEMPT', style: TextStyle(fontSize: 12)),
                        onChanged: (v) => setState(() => l.legacyConfirmed = v ?? false),
                      ),
                    ] else ...[
                      Text('Scan each serialized 2D pack barcode. Scanned: ${l.codes.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.ok)),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: l.serialInputCtrl,
                            decoration: const InputDecoration(hintText: 'Scan GS1 DataMatrix code & press Enter…', isDense: true),
                            onSubmitted: (v) {
                              _handleBarcodeScan(v, targetLine: l);
                              l.serialInputCtrl.clear();
                            },
                          ),
                        ),
                      ]),
                      if (l.serials.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (var si = 0; si < l.serials.length; si++)
                              InputChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(l.serials[si].split('/').last, style: const TextStyle(fontSize: 11)),
                                onDeleted: () => setState(() {
                                  l.codes.removeAt(si);
                                  l.serials.removeAt(si);
                                }),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInlineNewMed(_RecLine l) {
    final d = l.addDraft!;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.accent.withOpacity(0.06), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.accent.withOpacity(0.5))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('New Medicine — verify details before saving:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.accent)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _kDosageForms.contains(d.dosageForm) ? d.dosageForm : 'Tablet',
                decoration: const InputDecoration(labelText: 'Item Type', isDense: true),
                items: [for (final f in _kDosageForms) DropdownMenuItem(value: f, child: Text(f))],
                onChanged: (v) => setState(() {
                  d.dosageForm = v ?? 'Tablet';
                  if (!_isStripForm(d.dosageForm)) {
                    d.upsCtrl.text = '1';
                    l.upsCtrl.text = '1';
                  }
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.nameCtrl, decoration: const InputDecoration(labelText: 'Brand Name *', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.strengthCtrl, decoration: const InputDecoration(labelText: 'Strength', isDense: true))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: d.genericCtrl, decoration: const InputDecoration(labelText: 'Generic Name', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.mfrCtrl, decoration: const InputDecoration(labelText: 'Company', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.drapCtrl, decoration: const InputDecoration(labelText: 'DRAP Reg. No.', isDense: true))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            if (_isStripForm(d.dosageForm)) ...[
              Expanded(child: TextField(controller: d.upsCtrl, onChanged: (v) => setState(() => l.upsCtrl.text = v), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units/Strip', isDense: true))),
              const SizedBox(width: 8),
            ],
            Expanded(child: TextField(controller: d.spbCtrl, onChanged: (v) => setState(() => l.spbCtrl.text = v), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Strips/Box', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.taxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sales Tax %', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: d.gtinCtrl, decoration: const InputDecoration(labelText: 'Barcode (GTIN)', isDense: true))),
            const SizedBox(width: 6),
            OutlinedButton(onPressed: () => setState(() => d.gtinCtrl.text = BarcodeUtil.generateInternal()), child: const Text('Auto')),
          ]),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: d.aiBusy ? null : () => _aiClassifyNewMed(l),
                icon: const Icon(Icons.auto_awesome, size: 15),
                label: Text(d.aiBusy ? 'Asking AI…' : 'AI: check Rx & schedule', style: const TextStyle(fontSize: 12)),
              ),
              FilterChip(label: const Text('Sch B'), selected: d.schB, onSelected: (v) => setState(() => d.schB = v)),
              FilterChip(label: const Text('Sch D'), selected: d.schD, onSelected: (v) => setState(() => d.schD = v)),
              FilterChip(label: const Text('Sch E'), selected: d.schE, onSelected: (v) => setState(() => d.schE = v)),
              FilterChip(label: const Text('Sch G'), selected: d.schG, onSelected: (v) => setState(() => d.schG = v)),
              FilterChip(label: const Text('Cold'), selected: d.cold, onSelected: (v) => setState(() => d.cold = v)),
              FilterChip(label: const Text('Rx'), selected: d.rx, onSelected: (v) => setState(() => d.rx = v)),
            ],
          ),
          if (d.aiNote.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(d.aiNote, style: const TextStyle(fontSize: 11.5, color: AppColors.warn))),
          if (d.error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(d.error, style: const TextStyle(fontSize: 11.5, color: AppColors.bad))),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(onPressed: _busy ? null : () => _saveNewMedInline(l), child: const Text('Save Medicine')),
            const SizedBox(width: 8),
            TextButton(onPressed: () => setState(() => l.addDraft = null), child: const Text('Cancel')),
          ]),
        ],
      ),
    );
  }
}
