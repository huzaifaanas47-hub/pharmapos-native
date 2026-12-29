import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../db/local_db.dart';
import '../theme.dart';
import '../services/sync_service.dart';
import '../utils/export_util.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _money = NumberFormat('#,##0.00');
  int _tab = 0; // 0=Profit, 1=Companies, 2=Exports
  DateTime _month = DateTime.now();
  Map<String, dynamic> _report = {};
  bool _loading = true;

  String get _monthKey => DateFormat('yyyy-MM').format(_month);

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
    setState(() => _loading = true);
    final r = await LocalDb.instance.profitReport(_monthKey);
    if (mounted) {
      setState(() {
        _report = r;
        _loading = false;
      });
    }
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta, 1));
    _load();
  }

  Future<void> _exportCsv(String kind) async {
    final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
    String csv;
    String file;
    if (kind == 'catalog') {
      final rows = await LocalDb.instance.getMedicines();
      csv = ExportUtil.toCsv(
        ['ID', 'Name', 'Generic', 'Strength', 'Company', 'Rack', 'Barcode', 'DRAP Reg', 'Stock', 'MRP', 'Cost', 'Batch', 'Expiry', 'Quarantined'],
        rows.map((m) => [m['id'], m['name'], m['generic_name'], m['strength'], m['manufacturer'], m['rack'], m['gtin'], m['drap_reg_no'], m['stock'], m['mrp'], m['cost'], m['fefo_batch'], m['fefo_expiry'], m['is_quarantined']]).toList(),
      );
      file = 'catalog-$stamp.csv';
    } else if (kind == 'sales') {
      final rows = await LocalDb.instance.getQueue();
      csv = ExportUtil.toCsv(
        ['Date', 'Invoice/Ref', 'Customer', 'Payment', 'Total', 'Discount', 'Summary', 'Status'],
        rows.map((s) => [s['created_at'], s['server_ref'] ?? s['client_uuid'], s['customer_name'], s['payment_method'], s['total'], s['discount'], s['summary'], s['status']]).toList(),
      );
      file = 'sales-$stamp.csv';
    } else if (kind == 'register') {
      final rows = await LocalDb.instance.getControlledRegister();
      csv = ExportUtil.toCsv(
        ['Date', 'Schedules', 'Medicine', 'Batch', 'Qty', 'Doctor', 'PMDC', 'Patient', 'Contact', 'Approved By'],
        rows.map((r) => [r['created_at'], r['schedules'], r['medicine_name'], r['batch_no'], r['qty_label'], r['doctor_name'], r['doctor_pmdc'], r['patient_name'], r['patient_contact'], r['approved_by']]).toList(),
      );
      file = 'controlled-register-$stamp.csv';
    } else if (kind == 'expenses') {
      final rows = await LocalDb.instance.getExpenses();
      csv = ExportUtil.toCsv(
        ['Date', 'Category', 'Amount', 'Note'],
        rows.map((e) => [e['spent_on'], e['category'], e['amount'], e['note']]).toList(),
      );
      file = 'expenses-$stamp.csv';
    } else {
      final json = await LocalDb.instance.exportFullBackupJson();
      final path = await ExportUtil.saveFile('pharmapos-backup-$stamp.json', json);
      if (mounted) showAppToast(context, 'Full JSON Backup saved:\n$path');
      return;
    }
    final path = await ExportUtil.saveFile(file, csv, openOnWindows: true);
    if (mounted) showAppToast(context, 'Saved:\n$path');
  }

  @override
  Widget build(BuildContext context) {
    final sales = (_report['sales'] as num?)?.toDouble() ?? 0;
    final cost = (_report['cost'] as num?)?.toDouble() ?? 0;
    final gross = (_report['gross'] as num?)?.toDouble() ?? 0;
    final exp = (_report['expenses'] as num?)?.toDouble() ?? 0;
    final net = (_report['net'] as num?)?.toDouble() ?? 0;
    final byPay = (_report['by_payment'] as Map<String, double>?) ?? {};
    final byCo = ((_report['by_company'] as Map<String, double>?) ?? {}).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topMeds = ((_report['top_meds'] as Map<String, double>?) ?? {}).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    final wide = MediaQuery.of(context).size.width >= 900;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Profit & Loss')),
                  ButtonSegment(value: 1, label: Text('Companies')),
                  ButtonSegment(value: 2, label: Text('Exports')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              if (_tab != 2)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton.outlined(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(DateFormat('MMM yyyy').format(_month), style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    IconButton.outlined(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _tab == 0
                  ? ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        GridView.count(
                          crossAxisCount: wide ? 5 : 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: wide ? 1.9 : 1.65,
                          children: [
                            _kpi('Total Sales', sales, AppColors.accent, muted),
                            _kpi('Est. Cost', cost, AppColors.indigo, muted),
                            _kpi('Gross Profit', gross, AppColors.ok, muted),
                            _kpi('Expenses', exp, AppColors.warn, muted),
                            _kpi('Net Profit', net, net >= 0 ? AppColors.ok : AppColors.bad, muted),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Payment Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 8),
                                if (byPay.isEmpty)
                                  Text('No sales recorded in $_monthKey.', style: TextStyle(color: muted))
                                else
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final e in byPay.entries)
                                        Chip(label: Text('${e.key}: Rs. ${_money.format(e.value)}', style: const TextStyle(fontWeight: FontWeight.bold))),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Top Selling Medicines', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 8),
                                if (topMeds.isEmpty)
                                  Text('No line-item sales yet.', style: TextStyle(color: muted))
                                else
                                  for (final e in topMeds.take(15))
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      child: Row(
                                        children: [
                                          Expanded(child: Text(e.key, overflow: TextOverflow.ellipsis)),
                                          Text('Rs. ${_money.format(e.value)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.ok)),
                                        ],
                                      ),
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
                            if (byCo.isEmpty)
                              const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No company sales data for this month.')))
                            else
                              for (final e in byCo)
                                Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ExpansionTile(
                                    leading: CircleAvatar(backgroundColor: AppColors.indigo.withOpacity(0.18), child: const Icon(Icons.business_outlined, color: AppColors.indigo, size: 18)),
                                    title: Text(e.key.isEmpty ? 'General' : e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    subtitle: Text(() {
                                      final old = (_report['previous_by_company'] as Map<String, double>?)?[e.key] ?? 0;
                                      if (old <= 0) return 'No sales the month before';
                                      final change = (e.value - old) * 100 / old;
                                      return '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}% vs the month before';
                                    }()),
                                    trailing: Text('Rs. ${_money.format(e.value)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.accent)),
                                    children: [
                                      for (final p in ((_report['company_products'] as Map<String, Map<String, double>>?)?[e.key] ?? {}).entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                                        ListTile(dense: true, title: Text(p.key), trailing: Text('Rs. ${_money.format(p.value)}')),
                                    ],
                                  ),
                                ),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            _exportTile('Medicine Catalog & Stock (CSV)', 'All items, barcodes, DRAP Reg #, MRP, Cost & batches', Icons.inventory_2_outlined, () => _exportCsv('catalog')),
                            _exportTile('Sales & Invoices Log (CSV)', 'All local and synced bills with payment method & discounts', Icons.receipt_long_outlined, () => _exportCsv('sales')),
                            _exportTile('Controlled Drug Register (CSV)', 'Schedule B / D / E entries for DRAP inspection', Icons.shield_outlined, () => _exportCsv('register')),
                            _exportTile('Expenses Report (CSV)', 'All recorded shop expenses by category & date', Icons.money_off_outlined, () => _exportCsv('expenses')),
                            _exportTile('Full Database Backup (JSON)', 'Complete snapshot of SQLite tables in Downloads/PharmaPOS', Icons.backup_outlined, () => _exportCsv('json')),
                          ],
                        ),
        ),
      ],
    );
  }

  Widget _kpi(String label, double val, Color col, Color? muted) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: muted)),
              const SizedBox(height: 6),
              Text('Rs. ${_money.format(val)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: col)),
            ],
          ),
        ),
      );

  Widget _exportTile(String title, String sub, IconData icon, VoidCallback onTap) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: CircleAvatar(backgroundColor: AppColors.accent.withOpacity(0.14), child: Icon(icon, color: AppColors.accent)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
          trailing: FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.download, size: 16), label: const Text('Export')),
        ),
      );
}
