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
  int _tab = 0; // 0=Udhar, 1=Expenses, 2=Reorder, 3=Suppliers
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _lowMeds = [];
  List<Map<String, dynamic>> _suppliers = [];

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
    final c = await LocalDb.instance.getCustomers();
    final e = await LocalDb.instance.getExpenses();
    final s = await LocalDb.instance.getSuppliers();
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
        _suppliers = s;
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
              if (SyncService.instance.autoSync && !SyncService.instance.offlineDemo) {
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
              final signed = isPaid ? -v : v;
              final noteText = note.text.trim();
              final localCid = c['id'] as int;
              final serverCid = (c['server_id'] as int?) ?? 0;
              await LocalDb.instance.addLedgerEntry(customerId: localCid, amount: signed, note: noteText);
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              await widget.onChanged();
              if (!SyncService.instance.offlineDemo) {
                await SyncService.instance.queueMutation(
                  endpoint: '/api/customers/ledger',
                  kind: 'UDHAR',
                  summary: '${isPaid ? 'Payment' : 'Udhar'} Rs. ${_money.format(v)} — ${c['name']}',
                  payload: {
                    'customer_id': serverCid,
                    'kind': isPaid ? 'paid' : 'udhar',
                    'amount': v,
                    'note': noteText,
                  },
                  meta: {'local_customer_id': localCid},
                );
                await _load();
                await widget.onChanged();
              }
              if (mounted) showAppToast(context, isPaid ? 'Payment recorded & syncing.' : 'Udhar added & syncing.');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _showLedger(Map<String, dynamic> c) async {
    final rows = await LocalDb.instance.getCustomerLedger(c['id'] as int);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ledger — ${c['name']}'),
        content: SizedBox(
          width: 420,
          child: rows.isEmpty
              ? const Text('No ledger entries yet.')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    final amt = (r['amount'] as num?)?.toDouble() ?? 0;
                    final col = amt > 0 ? AppColors.warn : AppColors.ok;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text((r['note'] ?? '').toString().isEmpty ? (amt > 0 ? 'Udhar' : 'Payment') : r['note'].toString()),
                      subtitle: Text(r['created_at'].toString().substring(0, 10), style: const TextStyle(fontSize: 11)),
                      trailing: Text('${amt > 0 ? '+' : ''}Rs. ${_money.format(amt)}', style: TextStyle(fontWeight: FontWeight.bold, color: col)),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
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
                final spentOn = DateFormat('yyyy-MM-dd').format(DateTime.now());
                final noteText = note.text.trim();
                final localExpId = await LocalDb.instance.addExpense(
                  category: cat,
                  amount: v,
                  spentOn: spentOn,
                  note: noteText,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                await widget.onChanged();
                if (!SyncService.instance.offlineDemo) {
                  await SyncService.instance.queueMutation(
                    endpoint: '/api/expenses',
                    kind: 'EXPENSE',
                    summary: '$cat Rs. ${_money.format(v)}${noteText.isNotEmpty ? ' • $noteText' : ''}',
                    payload: {
                      'category': cat,
                      'amount': v,
                      'spent_on': spentOn,
                      'note': noteText,
                    },
                    meta: {'local_expense_id': localExpId},
                  );
                  await _load();
                  await widget.onChanged();
                }
                if (mounted) showAppToast(context, 'Expense saved & syncing.');
              },
              child: const Text('Save Expense'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editSupplier([Map<String, dynamic>? existing]) async {
    final name = TextEditingController(text: (existing?['name'] ?? '').toString());
    final lic = TextEditingController(text: (existing?['drug_license_no'] ?? '').toString());
    final phone = TextEditingController(text: (existing?['phone'] ?? '').toString());
    final addr = TextEditingController(text: (existing?['address'] ?? '').toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Distributor / Supplier' : 'Edit Supplier'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Company / Distributor Name *')),
                const SizedBox(height: 8),
                TextField(controller: lic, decoration: const InputDecoration(labelText: 'Drug License #')),
                const SizedBox(height: 8),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone / WhatsApp')),
                const SizedBox(height: 8),
                TextField(controller: addr, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (name.text.trim().isEmpty) return;
              final localSupId = await LocalDb.instance.saveSupplier(
                id: existing?['id'] as int?,
                name: name.text,
                license: lic.text,
                phone: phone.text,
                address: addr.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              await widget.onChanged();
              if (!SyncService.instance.offlineDemo) {
                await SyncService.instance.queueMutation(
                  endpoint: '/api/suppliers',
                  kind: 'SUPPLIER',
                  summary: '${existing == null ? 'Add' : 'Edit'} supplier: ${name.text.trim()}',
                  payload: {
                    if (existing?['server_id'] != null) 'id': existing!['server_id'],
                    'name': name.text.trim(),
                    'drug_license_no': lic.text.trim(),
                    'phone': phone.text.trim(),
                    'address': addr.text.trim(),
                  },
                  meta: {'local_supplier_id': localSupId},
                );
                await _load();
                await widget.onChanged();
              }
              if (mounted) showAppToast(context, 'Supplier saved & syncing.');
            },
            child: const Text('Save Supplier'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalUdhar = _customers.fold<double>(0, (s, c) => s + (((c['balance'] as num?)?.toDouble() ?? 0) > 0 ? (c['balance'] as num).toDouble() : 0));
    final totalExp = _expenses.fold<double>(0, (s, e) => s + ((e['amount'] as num?)?.toDouble() ?? 0));
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.18))),
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, icon: Icon(Icons.account_balance_wallet_outlined, size: 16), label: Text('Udhar')),
                      ButtonSegment(value: 1, icon: Icon(Icons.payments_outlined, size: 16), label: Text('Expenses')),
                      ButtonSegment(value: 2, icon: Icon(Icons.low_priority, size: 16), label: Text('Reorder')),
                      ButtonSegment(value: 3, icon: Icon(Icons.local_shipping_outlined, size: 16), label: Text('Suppliers')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (_tab == 0)
                FilledButton.icon(
                  onPressed: _addCustomer,
                  icon: const Icon(Icons.person_add, size: 17),
                  label: const Text('Add Customer'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: const Color(0xFF041320),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              if (_tab == 1)
                FilledButton.icon(
                  onPressed: _addExpense,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Add Expense'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: const Color(0xFF041320),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              if (_tab == 3)
                FilledButton.icon(
                  onPressed: () => _editSupplier(),
                  icon: const Icon(Icons.local_shipping_outlined, size: 17),
                  label: const Text('Add Supplier'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: const Color(0xFF041320),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0
              ? ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardTheme.color ?? AppColors.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.purple.withOpacity(0.35)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 4,
                            height: 44,
                            decoration: BoxDecoration(color: AppColors.purple, borderRadius: BorderRadius.circular(4)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Total Udhar to Collect', style: TextStyle(fontSize: 12.5, color: muted, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 2),
                                Text('Rs. ${_money.format(totalUdhar)}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.purple)),
                              ],
                            ),
                          ),
                          Chip(
                            label: Text('${_customers.length} Customer${_customers.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            backgroundColor: AppColors.purple.withOpacity(0.14),
                            side: BorderSide.none,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_customers.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No customers yet. Tap + Add Customer.'))),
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
                                        Text(c['phone'].toString().isEmpty ? 'No phone' : c['phone'].toString(), style: TextStyle(fontSize: 12, color: muted)),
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
                                runSpacing: 6,
                                children: [
                                  OutlinedButton(onPressed: () => _ledgerEntry(c, false), child: const Text('+ Udhar')),
                                  FilledButton(
                                    onPressed: () => _ledgerEntry(c, true),
                                    style: FilledButton.styleFrom(backgroundColor: AppColors.ok, foregroundColor: const Color(0xFF041E16)),
                                    child: const Text('Receive Payment'),
                                  ),
                                  TextButton.icon(onPressed: () => _showLedger(c), icon: const Icon(Icons.history, size: 15), label: const Text('History')),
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
                            title: Text('Total Expenses Recorded', style: TextStyle(fontSize: 12, color: muted)),
                            subtitle: Text('Rs. ${_money.format(totalExp)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.warn)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_expenses.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No expenses yet. Tap + Add Expense.'))),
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
                                      final sid = e['server_id'] as int?;
                                      await LocalDb.instance.deleteExpense(e['id'] as int);
                                      await _load();
                                      await widget.onChanged();
                                      if (!SyncService.instance.offlineDemo && sid != null && sid > 0) {
                                        await SyncService.instance.queueMutation(
                                          endpoint: '/api/expenses/delete',
                                          kind: 'EXPENSE_DEL',
                                          summary: 'Delete expense: ${e['category']} Rs. ${_money.format((e['amount'] as num?)?.toDouble() ?? 0)}',
                                          payload: {'id': sid},
                                        );
                                        await _load();
                                        await widget.onChanged();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    )
                  : _tab == 2
                      ? ListView(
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
                        )
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            if (_suppliers.isEmpty)
                              const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No suppliers yet. Tap + Add Supplier.')))
                            else
                              for (final s in _suppliers)
                                Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    leading: CircleAvatar(backgroundColor: AppColors.accent.withOpacity(0.14), child: const Icon(Icons.local_shipping_outlined, color: AppColors.accent, size: 19)),
                                    title: Text(s['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                    subtitle: Text([
                                      if ((s['drug_license_no'] ?? '').toString().isNotEmpty) 'DL: ${s['drug_license_no']}',
                                      if ((s['phone'] ?? '').toString().isNotEmpty) s['phone'].toString(),
                                      if ((s['address'] ?? '').toString().isNotEmpty) s['address'].toString(),
                                    ].join(' • ')),
                                    trailing: IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _editSupplier(s)),
                                  ),
                                ),
                          ],
                        ),
        ),
      ],
    );
  }
}
