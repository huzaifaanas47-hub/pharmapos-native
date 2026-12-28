import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';

class ToolsScreen extends StatefulWidget {
  final Future<void> Function() onSync;
  final Future<void> Function() onChanged;
  const ToolsScreen({super.key, required this.onSync, required this.onChanged});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  int _tab = 0; // 0=Sync Queue, 1=Cold-Chain, 2=Recall/Expiry
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _medsQueue = [];
  List<Map<String, dynamic>> _recQueue = [];
  List<Map<String, dynamic>> _temps = [];
  List<Map<String, dynamic>> _recallList = [];
  final _zone = 'FRIDGE';
  String _selectedZone = 'FRIDGE';
  final _tempCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _recallCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await LocalDb.instance.getQueue();
    final m = await LocalDb.instance.getPendingMedicines();
    final r = await LocalDb.instance.getReceivingQueue();
    final t = await LocalDb.instance.getTemperatureLogs();
    final allMeds = await LocalDb.instance.getMedicines(query: _recallCtrl.text);
    if (mounted) {
      setState(() {
        _sales = s;
        _medsQueue = m;
        _recQueue = r;
        _temps = t;
        _recallList = allMeds;
      });
    }
  }

  Future<void> _saveTemp() async {
    final val = double.tryParse(_tempCtrl.text);
    if (val == null) return;
    final out = _selectedZone == 'FRIDGE' ? (val < 2 || val > 8) : (val < 15 || val > 30);
    if (out && _noteCtrl.text.trim().isEmpty) {
      return showAppToast(context, 'Out of range! Write a corrective action note.');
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
    if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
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
    ];
    final pending = allEntries.where((e) => e['status'] == 'PENDING').length;
    final synced = allEntries.where((e) => e['status'] == 'SYNCED').length;
    final errs = allEntries.where((e) => e['status'] == 'ERROR').length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 0, label: Text('Sync ($pending)')),
              const ButtonSegment(value: 1, label: Text('Cold-Chain')),
              const ButtonSegment(value: 2, label: Text('Recall/Exp')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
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
                          _stat('Pending', '$pending', AppColors.warn),
                          const SizedBox(width: 8),
                          _stat('Synced', '$synced', AppColors.ok),
                          const SizedBox(width: 8),
                          _stat('Errors', '$errs', AppColors.bad),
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
                )
              : _tab == 1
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
                                        onChanged: (v) => setState(() => _selectedZone = v ?? _zone),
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
                          child: TextField(
                            controller: _recallCtrl,
                            onChanged: (_) => _load(),
                            decoration: const InputDecoration(hintText: 'Search batch #, medicine name or GTIN…', prefixIcon: Icon(Icons.search)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: _recallList.length,
                            itemBuilder: (_, i) {
                              final m = _recallList[i];
                              final exp = (m['fefo_expiry'] ?? '').toString();
                              final dt = exp.length >= 10 ? DateTime.tryParse(exp.substring(0, 10)) : null;
                              final isExp = dt != null && dt.isBefore(DateTime.now());
                              final isSoon = dt != null && !isExp && dt.isBefore(DateTime.now().add(const Duration(days: 90)));
                              final col = isExp ? AppColors.bad : (isSoon ? AppColors.warn : AppColors.ok);
                              return Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: ListTile(
                                  leading: Icon(isExp ? Icons.dangerous_outlined : Icons.verified_outlined, color: col),
                                  title: Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('Batch: ${m['fefo_batch'] ?? '—'} • Exp: $exp • Stock: ${m['stock']}', style: const TextStyle(fontSize: 12)),
                                  trailing: Chip(
                                    label: Text(isExp ? 'EXPIRED' : (isSoon ? 'SOON' : 'OK'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: col)),
                                    backgroundColor: col.withOpacity(0.14),
                                    side: BorderSide.none,
                                  ),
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

  Widget _stat(String label, String val, Color col) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Colors.white60)),
              Text(val, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: col)),
            ],
          ),
        ),
      );
}
