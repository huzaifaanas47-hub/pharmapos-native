import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import 'return_dialog.dart';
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
    _load();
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
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openReturnDialog(sale);
                  },
                  icon: const Icon(Icons.undo, size: 16, color: AppColors.bad),
                  label: const Text('Return items', style: TextStyle(color: AppColors.bad)),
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

  Future<void> _openReturnDialog(Map<String, dynamic> sale) async {
    final invoice = sale['server_ref']?.toString() ?? '';
    final sync = SyncService.instance;
    if (sale['status'] != 'SYNCED' || invoice.isEmpty || sync.offlineDemo) {
      showAppToast(context, 'Sync this bill to the server first. Returns need internet.', isError: true);
      return;
    }
    final done = await showDialog<bool>(context: context, builder: (_) => ReturnDialog(sale: sale, invoice: invoice));
    if (done == true) {
      await sync.refreshCatalog();
      await _load();
      await widget.onChanged();
    }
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
