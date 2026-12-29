import '../services/sync_service.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../db/local_db.dart';
import '../theme.dart';
import '../utils/export_util.dart';

class BillsScreen extends StatefulWidget {
  final Future<void> Function() onChanged;
  const BillsScreen({super.key, required this.onChanged});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final _money = NumberFormat('#,##0.00');
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _returns = [];
  String _payFilter = 'ALL';
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    SyncService.instance.addListener(_onSync);
    _load();
  }

  void _onSync() {
    if (mounted && !SyncService.instance.isSyncing) _load();
  }

  @override
  void dispose() {
    SyncService.instance.removeListener(_onSync);
    super.dispose();
  }

  Future<void> _load() async {
    final s = await LocalDb.instance.getQueue();
    final r = await LocalDb.instance.getReturns();
    if (mounted) {
      setState(() {
        _sales = s;
        _returns = r;
      });
    }
  }

  Future<void> _printBill(Map<String, dynamic> sale, String widthMm) async {
    final st = await LocalDb.instance.getStoreSettings();
    final payload = jsonDecode(sale['payload'].toString()) as Map<String, dynamic>;
    final items = (payload['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final total = (sale['total'] as num?)?.toDouble() ?? 0;
    final disc = (sale['discount'] as num?)?.toDouble() ?? 0;
    final paid = double.tryParse((payload['paid'] ?? total).toString()) ?? total;
    final path = await ExportUtil.printReceiptHtml(
      storeName: st['store_name'].toString(),
      address: st['address'].toString(),
      phone: st['phone'].toString(),
      footer: st['receipt_footer'].toString(),
      invoiceNo: sale['server_ref']?.toString() ?? 'LOCAL-${sale['id']}',
      dateStr: sale['created_at'].toString().replaceFirst('T', ' ').substring(0, 16),
      customerName: (sale['customer_name'] ?? 'Walk-in').toString(),
      paymentMethod: (sale['payment_method'] ?? 'CASH').toString(),
      items: items,
      subtotal: total + disc,
      discount: disc,
      total: total,
      paid: paid,
      change: (paid - total) > 0 ? paid - total : 0,
      widthMm: widthMm,
    );
    if (mounted) showAppToast(context, 'Receipt saved & opened: $path');
  }

  String _formatSlip(Map<String, dynamic> sale) {
    final payload = jsonDecode(sale['payload'].toString()) as Map<String, dynamic>;
    final items = (payload['items'] as List?) ?? [];
    final buf = StringBuffer()
      ..writeln('Invoice: ${sale['server_ref'] ?? 'LOCAL-' + sale['id'].toString()}')
      ..writeln('Date: ${sale['created_at'].toString().replaceFirst('T', ' ').substring(0, 16)}')
      ..writeln('Customer: ${sale['customer_name'] ?? 'Walk-in'}')
      ..writeln('Payment: ${sale['payment_method'] ?? 'CASH'}')
      ..writeln('----------------------------');
    for (final it in items) {
      final m = it as Map<String, dynamic>;
      buf.writeln('${m['name'] ?? ('Item #' + m['medicine_id'].toString())} | ${m['qty']}x ${m['unit']}');
    }
    buf
      ..writeln('----------------------------')
      ..writeln('Discount: Rs. ${_money.format((sale['discount'] as num?)?.toDouble() ?? 0)}')
      ..writeln('TOTAL: Rs. ${_money.format((sale['total'] as num?)?.toDouble() ?? 0)}');
    return buf.toString();
  }

  Future<void> _openBill(Map<String, dynamic> sale) async {
    final payload = jsonDecode(sale['payload'].toString()) as Map<String, dynamic>;
    final items = (payload['items'] as List?) ?? [];
    final slip = _formatSlip(sale);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.border)),
        title: Row(children: [
          Expanded(child: Text(sale['server_ref']?.toString() ?? 'Offline Bill #${sale['id']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          Chip(label: Text(sale['status'].toString(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)), backgroundColor: (sale['status'] == 'SYNCED' ? AppColors.ok : AppColors.warn).withOpacity(0.16), side: BorderSide.none),
        ]),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)), child: SelectableText(slip, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45))),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(onPressed: () => _printBill(sale, '80'), icon: const Icon(Icons.print, size: 15), label: const Text('Print 80mm')),
                    OutlinedButton.icon(onPressed: () => _printBill(sale, '58'), icon: const Icon(Icons.print, size: 15), label: const Text('Print 58mm')),
                    OutlinedButton.icon(onPressed: () => _printBill(sale, '190'), icon: const Icon(Icons.description_outlined, size: 15), label: const Text('Print A4')),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Return Items', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 6),
                for (final it in items)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text((it['name'] ?? 'Item #${it['medicine_id']}').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${it['qty']} × ${it['unit']} (${it['base_qty'] ?? it['qty']} units)'),
                      trailing: TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openReturnDialog(sale, Map<String, dynamic>.from(it as Map));
                        },
                        child: const Text('Return', style: TextStyle(color: AppColors.bad, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: slip));
              if (mounted) showAppToast(context, 'Receipt copied!');
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _openReturnDialog(Map<String, dynamic> sale, Map<String, dynamic> item) async {
    final maxUnits = (item['base_qty'] as int?) ?? (item['qty'] as int?) ?? 1;
    final qps = await LocalDb.instance.getQualifiedPersons();
    if (!mounted) return;
    var qty = 1;
    var restock = true;
    int? qpId = qps.isNotEmpty ? (qps.first['id'] as int?) : null;
    final reasonCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    final lineTotal = (sale['total'] as num?)?.toDouble() ?? 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final estRefund = maxUnits > 0 ? (lineTotal * qty / maxUnits) : 0.0;
          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: Text('Return ${item['name'] ?? 'Item'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Text('Units: '),
                    IconButton.filledTonal(onPressed: () => setD(() => qty = (qty - 1).clamp(1, maxUnits)), icon: const Icon(Icons.remove)),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('$qty / $maxUnits', style: const TextStyle(fontWeight: FontWeight.bold))),
                    IconButton.filledTonal(onPressed: () => setD(() => qty = (qty + 1).clamp(1, maxUnits)), icon: const Icon(Icons.add)),
                  ]),
                  const SizedBox(height: 8),
                  Text('Refund: Rs. ${_money.format(estRefund)}', style: const TextStyle(color: AppColors.ok, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Reason for return')),
                  CheckboxListTile(value: restock, onChanged: (v) => setD(() => restock = v ?? true), title: const Text('Return to saleable stock', style: TextStyle(fontSize: 13)), contentPadding: EdgeInsets.zero),
                  if (!SyncService.instance.offlineDemo && qps.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      value: qpId,
                      decoration: const InputDecoration(labelText: 'Approver (if PIN required)'),
                      items: [for (final q in qps) DropdownMenuItem(value: q['id'] as int, child: Text('${q['full_name']}'))],
                      onChanged: (v) => setD(() => qpId = v),
                    ),
                    const SizedBox(height: 6),
                    TextField(controller: pinCtrl, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Approval PIN (if controlled/required)', counterText: '')),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final invRef = sale['server_ref']?.toString() ?? 'LOCAL-${sale['id']}';
                  final mid = (item['medicine_id'] as int?) ?? 0;
                  final reason = reasonCtrl.text.trim().isEmpty ? 'Customer return' : reasonCtrl.text.trim();
                  await LocalDb.instance.recordReturn(
                    saleUuid: sale['client_uuid'].toString(),
                    invoiceRef: invRef,
                    medicineId: mid,
                    itemName: (item['name'] ?? 'Item').toString(),
                    qtyBase: qty,
                    refund: estRefund,
                    reason: reason,
                    restock: restock,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  await widget.onChanged();
                  if (!SyncService.instance.offlineDemo && !invRef.startsWith('LOCAL-') && mid > 0) {
                    await SyncService.instance.queueMutation(
                      endpoint: '/api/returns-by-invoice',
                      kind: 'RETURN',
                      summary: 'Return ${item['name']} ×$qty ($invRef)',
                      payload: {
                        'invoice_no': invRef,
                        'medicine_id': mid,
                        'qty_base': qty,
                        'reason': reason,
                        'restock': restock,
                        if (qpId != null && qpId! > 0) 'qp_id': qpId,
                        if (pinCtrl.text.trim().isNotEmpty) 'pin': pinCtrl.text.trim(),
                      },
                    );
                    await _load();
                    await widget.onChanged();
                  }
                  if (mounted) showAppToast(context, 'Return saved${restock ? ' & stock restored' : ''} & syncing.');
                },
                style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white),
                child: const Text('Confirm Return'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _sales.where((s) {
      if (_payFilter != 'ALL' && s['payment_method'] != _payFilter) return false;
      if (q.isNotEmpty && !'${s['server_ref'] ?? ''} ${s['summary']} ${s['customer_name'] ?? ''} ${s['payment_method'] ?? ''}'.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(children: [
            Expanded(child: TextField(controller: _searchCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Search invoices, customer, payment…', prefixIcon: Icon(Icons.search)))),
            const SizedBox(width: 8),
            SegmentedButton<int>(segments: [ButtonSegment(value: 0, label: Text('Bills (${_sales.length})')), ButtonSegment(value: 1, label: Text('Returns (${_returns.length})'))], selected: {_tab}, onSelectionChanged: (s) => setState(() => _tab = s.first)),
          ]),
        ),
        if (_tab == 0)
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in const ['ALL', 'CASH', 'CARD', 'WALLET', 'UDHAR'])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(f, style: const TextStyle(fontSize: 11.5)), selected: _payFilter == f, onSelected: (_) => setState(() => _payFilter = f))),
              ],
            ),
          ),
        Expanded(
          child: _tab == 0
              ? (filtered.isEmpty
                  ? const Center(child: Text('No bills match.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final s = filtered[i];
                        final st = s['status'].toString();
                        final col = st == 'SYNCED' ? AppColors.ok : (st == 'ERROR' ? AppColors.bad : AppColors.warn);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            onTap: () => _openBill(s),
                            leading: CircleAvatar(backgroundColor: AppColors.accent.withOpacity(0.14), child: const Icon(Icons.receipt_long, color: AppColors.accent)),
                            title: Text(s['server_ref']?.toString() ?? 'Offline Bill #${s['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${s['customer_name'] ?? 'Walk-in'} • ${s['payment_method'] ?? 'CASH'} • ${s['created_at'].toString().replaceFirst('T', ' ').substring(0, 16)}', style: const TextStyle(fontSize: 12)),
                            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text('Rs. ${_money.format((s['total'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent)),
                              Text(st, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: col)),
                            ]),
                          ),
                        );
                      },
                    ))
              : (_returns.isEmpty
                  ? const Center(child: Text('No returns recorded yet.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _returns.length,
                      itemBuilder: (_, i) {
                        final r = _returns[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(backgroundColor: AppColors.bad.withOpacity(0.14), child: const Icon(Icons.assignment_return, color: AppColors.bad)),
                            title: Text('${r['item_name']} (${r['qty_base']} units)', style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${r['invoice_ref']} • ${r['reason']} • ${r['restock'] == 1 ? 'Restocked' : 'Damaged'}', style: const TextStyle(fontSize: 12)),
                            trailing: Text('-Rs. ${_money.format((r['refund'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.bad)),
                          ),
                        );
                      },
                    )),
        ),
      ],
    );
  }
}
