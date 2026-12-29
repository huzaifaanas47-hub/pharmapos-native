import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../utils/export_util.dart';

class ComplianceScreen extends StatefulWidget {
  final Future<void> Function() onSync;
  final Future<void> Function() onChanged;
  const ComplianceScreen({super.key, required this.onSync, required this.onChanged});

  @override
  State<ComplianceScreen> createState() => _ComplianceScreenState();
}

class _ComplianceScreenState extends State<ComplianceScreen> {
  int _tab = 0; // 0=Register, 1=Recall/Quarantine, 2=Cold-Chain, 3=Sync Center
  final _regSearch = TextEditingController();
  final _recallSearch = TextEditingController();
  final _tempCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _selectedZone = 'FRIDGE';

  List<Map<String, dynamic>> _register = [];
  List<Map<String, dynamic>> _meds = [];
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _medsQueue = [];
  List<Map<String, dynamic>> _recQueue = [];
  List<Map<String, dynamic>> _temps = [];
  List<Map<String, dynamic>> _mutations = [];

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
    final reg = await LocalDb.instance.getControlledRegister(query: _regSearch.text);
    final meds = await LocalDb.instance.getMedicines(query: _recallSearch.text);
    final s = await LocalDb.instance.getQueue();
    final m = await LocalDb.instance.getPendingMedicines();
    final r = await LocalDb.instance.getReceivingQueue();
    final t = await LocalDb.instance.getTemperatureLogs();
    final mu = await LocalDb.instance.getMutations();
    if (mounted) {
      setState(() {
        _register = reg;
        _meds = meds;
        _sales = s;
        _medsQueue = m;
        _recQueue = r;
        _temps = t;
        _mutations = mu;
      });
    }
  }

  Future<void> _exportRegisterCsv() async {
    final csv = ExportUtil.toCsv(
      ['Date', 'Type', 'Invoice', 'Schedules', 'Medicine', 'Manufacturer', 'Batch', 'Qty', 'Doctor', 'PMDC', 'Patient', 'Contact', 'Approved By'],
      _register
          .map((r) => [
                r['created_at'],
                r['entry_type'],
                r['invoice_ref'],
                r['schedules'],
                r['medicine_name'],
                r['manufacturer'],
                r['batch_no'],
                r['qty_label'],
                r['doctor_name'],
                r['doctor_pmdc'],
                r['patient_name'],
                r['patient_contact'],
                r['approved_by'],
              ])
          .toList(),
    );
    final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
    final path = await ExportUtil.saveFile('controlled-register-$stamp.csv', csv, openOnWindows: true);
    if (mounted) showAppToast(context, 'Saved register CSV: $path');
  }

  Future<void> _toggleQuarantine(Map<String, dynamic> m) async {
    final isQ = (m['is_quarantined'] as int?) == 1;
    if (isQ) {
      final mid = m['id'] as int;
      await LocalDb.instance.setQuarantine(mid, false, '');
      await _load();
      await widget.onChanged();
      if (!SyncService.instance.offlineDemo && mid > 0) {
        await SyncService.instance.queueMutation(
          endpoint: '/api/recall-medicine',
          kind: 'RELEASE',
          summary: 'Release recall: ${m['name']}',
          payload: {'medicine_id': mid, 'action': 'release'},
        );
        await _load();
        await widget.onChanged();
      }
      if (mounted) showAppToast(context, 'Released ${m['name']} from quarantine & syncing.');
      return;
    }
    final refCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Quarantine / Recall — ${m['name']}'),
        content: TextField(
          controller: refCtrl,
          decoration: const InputDecoration(labelText: 'DRAP Recall Notice / Reason *', hintText: 'e.g. DRAP/QC/2026-14'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white),
            onPressed: () async {
              final ref = refCtrl.text.trim().isEmpty ? 'Manual Quarantine' : refCtrl.text.trim();
              final mid = m['id'] as int;
              await LocalDb.instance.setQuarantine(mid, true, ref);
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              await widget.onChanged();
              if (!SyncService.instance.offlineDemo && mid > 0) {
                await SyncService.instance.queueMutation(
                  endpoint: '/api/recall-medicine',
                  kind: 'RECALL',
                  summary: 'Recall ${m['name']} ($ref)',
                  payload: {'medicine_id': mid, 'action': 'recall', 'recall_ref': ref},
                );
                await _load();
                await widget.onChanged();
              }
              if (mounted) showAppToast(context, 'Batch quarantined & syncing to web.');
            },
            child: const Text('Quarantine Item'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveTemp() async {
    final val = double.tryParse(_tempCtrl.text);
    if (val == null) return;
    final out = _selectedZone == 'FRIDGE' ? (val < 2 || val > 8) : (val < 15 || val > 30);
    if (out && _noteCtrl.text.trim().isEmpty) {
      return showAppToast(context, 'Temperature out of range! Add a corrective action note.', isError: true);
    }
    await LocalDb.instance.addTemperature(
      clientUuid: const Uuid().v4(),
      zone: _selectedZone,
      readingC: val,
      note: _noteCtrl.text.trim(),
    );
    _tempCtrl.clear();
    _noteCtrl.clear();
    await _load();
    await widget.onChanged();
    if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
      await widget.onSync();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final allEntries = <Map<String, dynamic>>[
      for (final x in _sales) {'type': 'SALE', 'title': x['summary'], 'sub': x['server_ref'] ?? x['error_msg'] ?? x['created_at'], 'status': x['status']},
      for (final x in _medsQueue) {'type': 'ITEM', 'title': x['name'], 'sub': x['error_msg'] ?? x['created_at'], 'status': x['status']},
      for (final x in _recQueue) {'type': 'STOCK', 'title': '${x['supplier_name']} • ${x['invoice_no']}', 'sub': x['error_msg'] ?? x['created_at'], 'status': x['status']},
      for (final x in _temps) {'type': 'TEMP', 'title': '${x['zone']} — ${x['reading_c']} °C', 'sub': x['error_msg'] ?? x['created_at'], 'status': x['status']},
      for (final x in _mutations) {'type': x['kind'].toString(), 'title': x['summary'], 'sub': x['error_msg'] ?? x['created_at'], 'status': x['status']},
    ];
    final pending = allEntries.where((e) => e['status'] == 'PENDING').length;
    final synced = allEntries.where((e) => e['status'] == 'SYNCED').length;
    final errs = allEntries.where((e) => e['status'] == 'ERROR').length;
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<int>(
              segments: [
                const ButtonSegment(value: 0, label: Text('Register')),
                const ButtonSegment(value: 1, label: Text('Recall')),
                const ButtonSegment(value: 2, label: Text('Cold-Chain')),
                ButtonSegment(value: 3, label: Text('Sync ($pending)')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
        ),
        Expanded(
          child: _tab == 0
              ? Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _regSearch,
                              onChanged: (_) => _load(),
                              decoration: const InputDecoration(hintText: 'Search medicine, patient, doctor or batch…', prefixIcon: Icon(Icons.search)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(onPressed: _register.isEmpty ? null : _exportRegisterCsv, icon: const Icon(Icons.download, size: 17), label: const Text('CSV')),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _register.isEmpty
                          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No Schedule B / D / E controlled entries yet.\nDispensing controlled drugs in POS logs them here automatically.', textAlign: TextAlign.center)))
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              itemCount: _register.length,
                              itemBuilder: (_, i) {
                                final r = _register[i];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(child: Text(r['medicine_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
                                            Chip(
                                              label: Text((r['schedules'] ?? 'RX').toString(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.warn)),
                                              backgroundColor: AppColors.warn.withOpacity(0.14),
                                              side: BorderSide.none,
                                              visualDensity: VisualDensity.compact,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text('Qty: ${r['qty_label']} • Batch: ${r['batch_no']} • Bal: ${r['balance_after']}', style: TextStyle(fontSize: 12, color: muted)),
                                        Text('Patient: ${r['patient_name']} (${r['patient_contact']}) • Dr: ${r['doctor_name']} [${r['doctor_pmdc']}]', style: const TextStyle(fontSize: 12)),
                                        Text('Approved by: ${r['approved_by']} • ${r['created_at'].toString().substring(0, 16).replaceFirst('T', ' ')}', style: TextStyle(fontSize: 11, color: muted)),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                )
              : _tab == 1
                  ? Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: TextField(
                            controller: _recallSearch,
                            onChanged: (_) => _load(),
                            decoration: const InputDecoration(hintText: 'Search batch #, medicine, manufacturer or barcode…', prefixIcon: Icon(Icons.search)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _meds.length,
                            itemBuilder: (_, i) {
                              final m = _meds[i];
                              final isQ = (m['is_quarantined'] as int?) == 1;
                              final exp = (m['fefo_expiry'] ?? '').toString();
                              final dt = exp.length >= 10 ? DateTime.tryParse(exp.substring(0, 10)) : null;
                              final isExp = dt != null && dt.isBefore(DateTime.now());
                              final isSoon = dt != null && !isExp && dt.isBefore(DateTime.now().add(const Duration(days: 90)));
                              final col = isQ ? AppColors.bad : (isExp ? AppColors.bad : (isSoon ? AppColors.warn : AppColors.ok));
                              return Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: ListTile(
                                  leading: Icon(isQ ? Icons.block : (isExp ? Icons.dangerous_outlined : Icons.verified_outlined), color: col),
                                  title: Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text(
                                    'Batch: ${m['fefo_batch'] ?? '—'} • Exp: $exp • Stock: ${m['stock']}'
                                    '${isQ ? '\nQUARANTINED: ${m['recall_ref']}' : ''}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Wrap(
                                    spacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Chip(
                                        label: Text(isQ ? 'BLOCKED' : (isExp ? 'EXPIRED' : (isSoon ? 'SOON' : 'OK')), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: col)),
                                        backgroundColor: col.withOpacity(0.14),
                                        side: BorderSide.none,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      OutlinedButton(
                                        onPressed: () => _toggleQuarantine(m),
                                        child: Text(isQ ? 'Release' : 'Recall', style: TextStyle(fontSize: 11.5, color: isQ ? AppColors.ok : AppColors.bad)),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    )
                  : _tab == 2
                      ? ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    const Text('Cold-Chain Temperature Log', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: DropdownButtonFormField<String>(
                                            value: _selectedZone,
                                            decoration: const InputDecoration(labelText: 'Zone'),
                                            items: const [
                                              DropdownMenuItem(value: 'FRIDGE', child: Text('Fridge (2–8 °C)')),
                                              DropdownMenuItem(value: 'AMBIENT', child: Text('Ambient (15–30 °C)')),
                                            ],
                                            onChanged: (v) => setState(() => _selectedZone = v ?? 'FRIDGE'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(child: TextField(controller: _tempCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Temp (°C)'))),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: 'Corrective Action / Note')),
                                    const SizedBox(height: 10),
                                    FilledButton(onPressed: _saveTemp, child: const Text('Save Reading (Offline-Safe)')),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final l in _temps)
                              Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: ListTile(
                                  leading: Icon(l['is_excursion'] == 1 ? Icons.warning_amber : Icons.thermostat, color: l['is_excursion'] == 1 ? AppColors.bad : AppColors.accent),
                                  title: Text('${l['zone']} — ${l['reading_c']} °C', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('${l['note']} • ${l['created_at']}', style: const TextStyle(fontSize: 11.5)),
                                  trailing: Text(l['status'].toString(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: l['status'] == 'SYNCED' ? AppColors.ok : AppColors.warn)),
                                ),
                              ),
                          ],
                        )
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                children: [
                                  _stat('Pending', '$pending', AppColors.warn, muted),
                                  const SizedBox(width: 8),
                                  _stat('Synced', '$synced', AppColors.ok, muted),
                                  const SizedBox(width: 8),
                                  _stat('Errors', '$errs', AppColors.bad, muted),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      await LocalDb.instance.retryErrors();
                                      await widget.onSync();
                                      await _load();
                                    },
                                    icon: const Icon(Icons.replay, size: 17),
                                    label: const Text('Retry Errors'),
                                  ),
                                  const Spacer(),
                                  FilledButton.icon(
                                    onPressed: () async {
                                      await widget.onSync();
                                      await _load();
                                    },
                                    icon: const Icon(Icons.sync, size: 17),
                                    label: const Text('Sync Now'),
                                    style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: allEntries.isEmpty
                                  ? const Center(child: Text('Sync queue is clean.'))
                                  : ListView.builder(
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      itemCount: allEntries.length,
                                      itemBuilder: (_, i) {
                                        final e = allEntries[i];
                                        final st = e['status'].toString();
                                        final col = st == 'SYNCED' ? AppColors.ok : (st == 'ERROR' ? AppColors.bad : AppColors.warn);
                                        return Card(
                                          margin: const EdgeInsets.only(bottom: 7),
                                          child: ListTile(
                                            leading: Chip(label: Text(e['type'].toString(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)), visualDensity: VisualDensity.compact),
                                            title: Text(e['title'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                            subtitle: Text(e['sub'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                                            trailing: Text(st, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: col)),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
        ),
      ],
    );
  }

  Widget _stat(String label, String val, Color col, Color? muted) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: muted)),
                Text(val, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: col)),
              ],
            ),
          ),
        ),
      );
}
