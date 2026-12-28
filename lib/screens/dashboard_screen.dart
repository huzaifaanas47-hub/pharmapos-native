import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';

class DashboardScreen extends StatefulWidget {
  final void Function(int tabIndex) onNavigate;
  final Future<void> Function() onSync;
  const DashboardScreen({super.key, required this.onNavigate, required this.onSync});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _money = NumberFormat('#,##0');
  Map<String, dynamic> _stats = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await LocalDb.instance.dashboardStats();
    if (mounted) {
      setState(() {
        _stats = s;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final todayRev = (_stats['today_rev'] as num?)?.toDouble() ?? 0;
    final todayBills = (_stats['today_bills'] as int?) ?? 0;
    final monthRev = (_stats['month_rev'] as num?)?.toDouble() ?? 0;
    final monthExp = (_stats['month_exp'] as num?)?.toDouble() ?? 0;
    final refunds = (_stats['refunds'] as num?)?.toDouble() ?? 0;
    final udhar = (_stats['udhar'] as num?)?.toDouble() ?? 0;
    final lowStock = (_stats['low_stock'] as int?) ?? 0;
    final outStock = (_stats['out_stock'] as int?) ?? 0;
    final expiring = (_stats['expiring'] as int?) ?? 0;
    final medCount = (_stats['med_count'] as int?) ?? 0;
    final daily = (_stats['daily'] as Map<String, double>?) ?? {};
    final maxVal = daily.values.fold<double>(1, (m, v) => v > m ? v : m);
    final ref = SyncService.instance.referralCode;
    final wide = MediaQuery.of(context).size.width >= 900;

    return RefreshIndicator(
      onRefresh: () async {
        await widget.onSync();
        await _load();
      },
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Overview', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => widget.onNavigate(1),
                    icon: const Icon(Icons.point_of_sale, size: 17),
                    label: const Text('New Sale'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: const Color(0xFF041320)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate(3),
                    icon: const Icon(Icons.add_box_outlined, size: 17),
                    label: const Text('Add Item'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate(4),
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: const Text('Receive'),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Refresh',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: wide ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: wide ? 2.1 : 1.55,
            children: [
              _kpi('Today Revenue', 'Rs. ${_money.format(todayRev)}', '$todayBills sale${todayBills == 1 ? '' : 's'}', AppColors.accent, Icons.trending_up),
              _kpi('Month Revenue', 'Rs. ${_money.format(monthRev)}', 'All local bills', AppColors.ok, Icons.calendar_month_outlined),
              _kpi('Udhar Receivable', 'Rs. ${_money.format(udhar)}', 'Tap to collect', AppColors.purple, Icons.account_balance_wallet_outlined, onTap: () => widget.onNavigate(5)),
              _kpi('Month Expenses', 'Rs. ${_money.format(monthExp)}', 'Returns Rs. ${_money.format(refunds)}', AppColors.warn, Icons.receipt_long_outlined, onTap: () => widget.onNavigate(5)),
            ],
          ),
          const SizedBox(height: 12),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: _chartCard(daily, maxVal)),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: _referralCard(ref)),
              ],
            )
          else ...[
            _chartCard(daily, maxVal),
            const SizedBox(height: 12),
            _referralCard(ref),
          ],
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: wide ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: wide ? 2.3 : 1.7,
            children: [
              _alertTile('Catalog Items', '$medCount', AppColors.accent, Icons.inventory_2_outlined, () => widget.onNavigate(3)),
              _alertTile('Low Stock', '$lowStock', AppColors.warn, Icons.warning_amber_rounded, () => widget.onNavigate(3)),
              _alertTile('Out of Stock', '$outStock', AppColors.bad, Icons.remove_shopping_cart_outlined, () => widget.onNavigate(3)),
              _alertTile('Expiring ≤90d', '$expiring', const Color(0xFFFB923C), Icons.hourglass_bottom_outlined, () => widget.onNavigate(6)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpi(String label, String value, String sub, Color color, IconData icon, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.32)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white60, fontWeight: FontWeight.w600))),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
                  child: Icon(icon, size: 16, color: color),
                ),
              ],
            ),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _alertTile(String label, String value, Color color, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            CircleAvatar(backgroundColor: color.withOpacity(0.16), child: Icon(icon, size: 19, color: color)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chartCard(Map<String, double> daily, double maxVal) {
    final entries = daily.entries.toList();
    final total = daily.values.fold<double>(0, (s, v) => s + v);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('Last 7 Days Sales', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: AppColors.accent.withOpacity(0.14), borderRadius: BorderRadius.circular(99)),
                child: Text('Rs. ${_money.format(total)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.accent)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 130,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: entries.map((e) {
                final pct = (e.value / maxVal).clamp(0.04, 1.0);
                final dt = DateTime.tryParse(e.key);
                final dayLbl = dt == null ? e.key : DateFormat('E').format(dt);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (e.value > 0)
                          Text(_money.format(e.value), style: const TextStyle(fontSize: 9.5, color: Colors.white60)),
                        const SizedBox(height: 4),
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: e.value > 0 ? pct : 0.06,
                            widthFactor: 0.72,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                gradient: e.value > 0
                                    ? const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [AppColors.indigo, AppColors.accent])
                                    : null,
                                color: e.value > 0 ? null : AppColors.field,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(dayLbl, style: const TextStyle(fontSize: 11, color: Colors.white60)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _referralCard(String ref) {
    final base = SyncService.instance.serverUrl.replaceAll(RegExp(r'/+$'), '');
    final link = base.isNotEmpty && ref.isNotEmpty ? '$base/register-pharmacy?ref=$ref' : ref;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [AppColors.ok.withOpacity(0.14), AppColors.accent.withOpacity(0.08)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.ok.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Refer & Earn +10 Days', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.ok)),
          const SizedBox(height: 4),
          const Text('Share your referral number with another pharmacy — both get +10 bonus trial days automatically.', style: TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.field,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.ok.withOpacity(0.45)),
            ),
            child: Text(
              ref.isNotEmpty ? ref : 'Sign in to get code',
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 2.5, color: AppColors.ok),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: ref.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: link));
                    if (mounted) showAppToast(context, 'Referral link copied!');
                  },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Referral Link'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.ok, foregroundColor: const Color(0xFF041E16)),
          ),
        ],
      ),
    );
  }
}
