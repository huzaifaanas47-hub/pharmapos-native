import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';

class AccountsScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const AccountsScreen({super.key, required this.onChanged});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _money = NumberFormat('#,##0.00');
  int _tab = 0; // 0=Udhar, 1=Expenses, 2=Reorder
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _lowMeds = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await LocalDb.instance.getCustomers();
    final e = await LocalDb.instance.getExpenses();
    final all = await LocalDb.instance.getMedicines();
    final low = all.where((m) {
      final st = (m['stock'] as int?) ?? 0;
      final rl = (m['reorder_level'] as int?) ?? 0;
      return rl > 0 && st <= rl;
    }).toList();
    if (mounted) {
      setState(() {
        _customers = c;
        _expenses = e;
        _lowMeds = low;
      });
    }
  }

  Future<void> _addCustomer() async {
    final n = TextEditingController();
    final p = TextEditingController();
    final o = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Add Udhar Customer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: n, decoration: const InputDecoration(labelText: 'Customer Name *')),
            const SizedBox(height: 8),
            TextField(controller: p, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
            const SizedBox(height: 8),
            TextField(controller: o, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening Balance (Rs.)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (n.text.trim().isEmpty) return;
              await LocalDb.instance.addCustomer(name: n.text, phone: p.text, opening: double.tryParse(o.text) ?? 0);
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              await widget.onChanged();
              if (SyncService.instance.isOnline && !SyncService.instance.offlineDemo) {
                SyncService.instance.syncAll();
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _ledgerEntry(Map<String, dynamic> c, bool isPaid) async {
    final amt = TextEditingController();
    final note = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('${isPaid ? 'Receive Payment' : 'Add Udhar'} — ${c['name']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: amt, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (Rs.) *')),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note / Bill #')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final v = double.tryParse(amt.text) ?? 0;
              if (v <= 0) return;
              await LocalDb.instance.addLedgerEntry(customerId: c['id'] as int, amount: isPaid ? -v : v, note: note.text);
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              await widget.onChanged();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _addExpense() async {
    var cat = 'Supplies';
    final amt = TextEditingController();
    final note = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Expense'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: cat,
                decoration: const InputDecoration(labelText: 'Category'),
                items: const ['Rent', 'Salary', 'Utilities', 'Supplies', 'Transport', 'Other']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setD(() => cat = v ?? 'Other'),
              ),
              const SizedBox(height: 8),
              TextField(controller: amt, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (Rs.) *')),
              const SizedBox(height: 8),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'Note')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final v = double.tryParse(amt.text) ?? 0;
                if (v <= 0) return;
                await LocalDb.instance.addExpense(
                  category: cat,
                  amount: v,
                  spentOn: DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  note: note.text,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                await widget.onChanged();
              },
              child: const Text('Save Expense'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalUdhar = _customers.fold<double>(0, (s, c) => s + (((c['balance'] as num?)?.toDouble() ?? 0) > 0 ? (c['balance'] as num).toDouble() : 0));
    final totalExp = _expenses.fold<double>(0, (s, e) => s + ((e['amount'] as num?)?.toDouble() ?? 0));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Udhar')),
                    ButtonSegment(value: 1, label: Text('Expenses')),
                    ButtonSegment(value: 2, label: Text('Reorder')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              const SizedBox(width: 8),
              if (_tab == 0)
                FilledButton.icon(onPressed: _addCustomer, icon: const Icon(Icons.person_add, size: 17), label: const Text('Add')),
              if (_tab == 1)
                FilledButton.icon(onPressed: _addExpense, icon: const Icon(Icons.add, size: 17), label: const Text('Add')),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0
              ? ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      child: ListTile(
                        title: const Text('Total Udhar to Collect', style: TextStyle(fontSize: 12, color: Colors.white60)),
                        subtitle: Text('Rs. ${_money.format(totalUdhar)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.purple)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_customers.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No customers yet. Tap + Add.'))),
                    for (final c in _customers)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(c['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                        Text(c['phone'].toString().isEmpty ? 'No phone' : c['phone'].toString(), style: const TextStyle(fontSize: 12, color: Colors.white60)),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    'Rs. ${_money.format((c['balance'] as num?)?.toDouble() ?? 0)}',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: ((c['balance'] as num?)?.toDouble() ?? 0) > 0 ? AppColors.warn : AppColors.ok),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  OutlinedButton(onPressed: () => _ledgerEntry(c, false), child: const Text('+ Udhar')),
                                  FilledButton(
                                    onPressed: () => _ledgerEntry(c, true),
                                    style: FilledButton.styleFrom(backgroundColor: AppColors.ok, foregroundColor: const Color(0xFF041E16)),
                                    child: const Text('Receive Payment'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () async {
                                      final msg = 'Assalam o alaikum ${c['name']}, your pending balance at ${SyncService.instance.storeName} is Rs. ${_money.format((c['balance'] as num?)?.toDouble() ?? 0)}.';
                                      await Clipboard.setData(ClipboardData(text: msg));
                                      if (mounted) showAppToast(context, 'WhatsApp reminder copied!');
                                    },
                                    icon: const Icon(Icons.copy, size: 15),
                                    label: const Text('Reminder'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                )
              : _tab == 1
                  ? ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        Card(
                          child: ListTile(
                            title: const Text('Total Expenses Recorded', style: TextStyle(fontSize: 12, color: Colors.white60)),
                            subtitle: Text('Rs. ${_money.format(totalExp)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.warn)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_expenses.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No expenses yet. Tap + Add.'))),
                        for (final e in _expenses)
                          Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text('${e['category']} ${e['note'] ?? ''}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(e['spent_on'].toString(), style: const TextStyle(fontSize: 12)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Rs. ${_money.format((e['amount'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.warn)),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: AppColors.bad, size: 18),
                                    onPressed: () async {
                                      await LocalDb.instance.deleteExpense(e['id'] as int);
                                      await _load();
                                      await widget.onChanged();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        if (_lowMeds.isEmpty)
                          const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('All stocked items are above their reorder level!')))
                        else ...[
                          FilledButton.icon(
                            onPressed: () async {
                              final lines = _lowMeds.map((m) {
                                final rl = (m['reorder_level'] as int?) ?? 0;
                                final st = (m['stock'] as int?) ?? 0;
                                final order = (2 * rl - st).clamp(1, 9999);
                                return '${m['name']} ${m['strength']}: $order ${m['base_unit']}';
                              }).join('\n');
                              await Clipboard.setData(ClipboardData(text: 'Order for ${SyncService.instance.storeName}:\n$lines'));
                              if (mounted) showAppToast(context, 'Reorder list copied for WhatsApp!');
                            },
                            icon: const Icon(Icons.copy),
                            label: Text('Copy Order List (${_lowMeds.length} items)'),
                          ),
                          const SizedBox(height: 10),
                          for (final m in _lowMeds)
                            Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text('${m['name']} ${m['strength']}'.trim(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('In stock: ${m['stock']} • Alert at: ${m['reorder_level']}', style: const TextStyle(fontSize: 12)),
                                trailing: Text('Order ${(((m['reorder_level'] as int) * 2) - (m['stock'] as int)).clamp(1, 9999)}', style: const TextStyle(color: AppColors.warn, fontWeight: FontWeight.bold)),
                              ),
                            ),
                        ],
                      ],
                    ),
        ),
      ],
    );
  }
}
