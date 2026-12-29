import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/sync_service.dart';
import '../db/local_db.dart';

/// Saved patients and their regular medicines. Stored on this device only.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key, required this.store, required this.onSell});
  final String store;
  final VoidCallback onSell;

  /// medicine id -> quantity, picked up by the counter.
  static Map<int, int> pending = {};

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  List<Map<String, Object?>> _rows = [];
  List<Map<String, dynamic>> _meds = [];
  String _q = '';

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
    final d = await LocalDb.instance.db;
    await d.execute('CREATE TABLE IF NOT EXISTS patients (id INTEGER PRIMARY KEY AUTOINCREMENT, store TEXT, name TEXT, phone TEXT, doctor TEXT, valid_until TEXT, meds TEXT)');
    final rows = await d.query('patients', where: 'store = ?', whereArgs: [widget.store], orderBy: 'name');
    final meds = await LocalDb.instance.getMedicines();
    if (mounted) setState(() { _rows = rows; _meds = meds; });
  }

  Map<int, int> _medsOf(Map<String, Object?> p) =>
      (jsonDecode('${p['meds'] ?? '{}'}') as Map).map((k, v) => MapEntry(int.parse('$k'), v as int));

  bool _scheduled(Map m) => ['b', 'd', 'e', 'g'].any((s) => m['is_schedule_$s'] == 1);

  Future<void> _edit([Map<String, Object?>? p]) async {
    final c = [for (final k in ['name', 'phone', 'doctor', 'valid_until']) TextEditingController(text: '${p?[k] ?? ''}')];
    const labels = ['Patient name', 'Phone', 'Doctor', 'Prescription valid until (YYYY-MM-DD)'];
    final picked = p == null ? <int, int>{} : _medsOf(p);
    String error = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(p == null ? 'New patient' : 'Edit patient'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < 4; i++) TextField(controller: c[i], decoration: InputDecoration(labelText: labels[i])),
                DropdownButton<int>(
                  isExpanded: true,
                  hint: const Text('Add a regular medicine'),
                  items: [for (final m in _meds.where((m) => !_scheduled(m))) DropdownMenuItem(value: m['id'] as int, child: Text('${m['name']}'))],
                  onChanged: (id) => set(() => picked[id!] = (picked[id] ?? 0) + 1),
                ),
                Wrap(spacing: 6, children: [
                  for (final m in _meds.where((m) => picked.containsKey(m['id'])))
                    InputChip(label: Text('${m['name']} × ${picked[m['id']]}'), onDeleted: () => set(() => picked.remove(m['id']))),
                ]),
                if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.redAccent)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final date = c[3].text.trim();
                if (c[0].text.trim().isEmpty || c[1].text.trim().isEmpty) {
                  set(() => error = 'Enter the name and phone number.');
                } else if (date.isNotEmpty && DateTime.tryParse(date) == null) {
                  set(() => error = 'Write the date as YYYY-MM-DD.');
                } else if (_meds.any((m) => picked.containsKey(m['id']) && m['needs_rx'] == 1) && (c[2].text.trim().isEmpty || date.isEmpty)) {
                  set(() => error = 'Prescription medicines need the doctor and valid-until date.');
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Save patient'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final row = <String, Object?>{'store': widget.store, 'name': c[0].text.trim(), 'phone': c[1].text.trim(), 'doctor': c[2].text.trim(), 'valid_until': c[3].text.trim(), 'meds': jsonEncode(picked.map((k, v) => MapEntry('$k', v)))};
    final d = await LocalDb.instance.db;
    final localPid = p == null ? await d.insert('patients', row) : (p['id'] as int);
    if (p != null) {
      await d.update('patients', row, where: 'id = ?', whereArgs: [localPid]);
    }
    if (!SyncService.instance.offlineDemo) {
      final serverId = p?['server_id'] as int?;
      final validUntil = c[3].text.trim();
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);
      await SyncService.instance.queueMutation(
        endpoint: '/api/patient',
        kind: 'PATIENT',
        summary: '${p == null ? 'Add' : 'Edit'} patient: ${c[0].text.trim()}',
        payload: {
          if (serverId != null && serverId > 0) 'id': serverId,
          'name': c[0].text.trim(),
          'phone': c[1].text.trim(),
          'doctor_name': c[2].text.trim(),
          'doctor_pmdc': '',
          if (validUntil.isNotEmpty) ...{
            'rx_date': todayStr.compareTo(validUntil) <= 0 ? todayStr : validUntil,
            'valid_until': validUntil,
          },
          'meds': [
            for (final entry in picked.entries)
              if (entry.key > 0) {'medicine_id': entry.key, 'qty': entry.value},
          ],
        },
        meta: {'local_patient_id': localPid},
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _rows.where((p) => '${p['name']} ${p['phone']}'.toLowerCase().contains(_q.toLowerCase())).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.person_add), label: const Text('New patient')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Search name or phone', prefixIcon: Icon(Icons.search))),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('No patients found. Add one to repeat their medicines quickly.'))
              : ListView(children: [
                  for (final p in list)
                    ListTile(
                      title: Text('${p['name']}'),
                      subtitle: Text('${p['phone']}${'${p['valid_until']}'.isEmpty ? '' : ', prescription until ${p['valid_until']}'}'),
                      onTap: () => _edit(p),
                      trailing: FilledButton(
                        onPressed: _medsOf(p).isEmpty
                            ? null
                            : () {
                                final until = DateTime.tryParse('${p['valid_until']}');
                                final expired = until != null && until.add(const Duration(days: 1)).isBefore(DateTime.now());
                                final needsRx = _meds.any((m) => _medsOf(p).containsKey(m['id']) && m['needs_rx'] == 1);
                                if (expired && needsRx) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Prescription expired. Get a new one first.')));
                                  return;
                                }
                                PatientsScreen.pending = _medsOf(p);
                                widget.onSell();
                              },
                        child: const Text('Add to bill'),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }
}
