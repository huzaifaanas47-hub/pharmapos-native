import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/sync_service.dart';
import '../theme.dart';
import 'scanner.dart';

/// Website features that need the server: general products, FBR settings and the web-only pages.
class WebFeatures extends StatelessWidget {
  const WebFeatures({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SyncService.instance;
    final admin = s.role.toUpperCase() == 'ADMIN';
    Widget page(String title, String path, IconData icon) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: const Text('Opens your website'),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () async {
            if (!await launchUrl(Uri.parse('${s.serverUrl}$path'), mode: LaunchMode.externalApplication) && context.mounted) {
              showAppToast(context, 'Could not open the browser.', isError: true);
            }
          },
        );
    return Card(
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.shopping_basket_outlined),
          title: const Text('Add general product'),
          subtitle: const Text('Soap, sanitizer, diapers and other non-medicine stock'),
          onTap: () => showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const _ProductDialog()),
        ),
        if (admin)
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('FBR connection'),
            onTap: () => showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const _FbrDialog()),
          ),
        if (s.serverUrl.isNotEmpty) ...[
          page('My account and password', '/account', Icons.manage_accounts_outlined),
          page('Companies', '/companies', Icons.factory_outlined),
          page('Exports', '/exports', Icons.file_download_outlined),
          page('Medicine search', '/med-search', Icons.travel_explore_outlined),
        ],
      ]),
    );
  }
}

Widget _field(TextEditingController c, String label, {bool number = false, bool secret = false, String? hint, Widget? suffix, void Function(String)? onSubmitted}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        obscureText: secret,
        onSubmitted: onSubmitted,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
      ),
    );

class _ProductDialog extends StatefulWidget {
  const _ProductDialog();
  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final f = {for (final k in ['barcode', 'name', 'category', 'size', 'company', 'cost', 'price', 'qty', 'reorder_level', 'tax_rate', 'expiry_date']) k: TextEditingController()};
  bool noExpiry = true;
  bool busy = false;
  String message = '';

  @override
  void dispose() {
    for (final c in f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _lookup() async {
    final code = cleanCode(f['barcode']!.text);
    if (code.isEmpty) return;
    try {
      final r = await SyncService.instance.apiGet('/api/product?code=${Uri.encodeQueryComponent(code)}');
      if (!mounted) return;
      setState(() {
        if (r['found'] == true) {
          for (final k in ['name', 'category', 'size', 'company', 'cost', 'price', 'tax_rate', 'reorder_level']) {
            f[k]!.text = '${r[k] ?? ''}';
          }
          message = 'Already in stock list. Enter the quantity received.';
        } else {
          message = 'New product. Fill in the details.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => message = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      final r = await SyncService.instance.apiPost('/api/product', {
        for (final e in f.entries) e.key: e.value.text.trim(),
        'barcode': cleanCode(f['barcode']!.text),
        'no_expiry': noExpiry,
      });
      SyncService.instance.syncAll(forcePull: true);
      if (!mounted) return;
      setState(() {
        message = '${r['message'] ?? 'Saved.'}';
        for (final c in f.values) {
          c.clear();
        }
      });
    } catch (e) {
      if (mounted) setState(() => message = '$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add general product'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 4),
              _field(f['barcode']!, 'Barcode (optional)', hint: 'Scan, then press Enter', onSubmitted: (_) => _lookup(), suffix: IconButton(tooltip: 'Look up', icon: const Icon(Icons.search), onPressed: _lookup)),
              _field(f['name']!, 'Product name'),
              _field(f['category']!, 'Category', hint: 'Soap, Diapers…'),
              _field(f['size']!, 'Size (optional)'),
              _field(f['company']!, 'Company'),
              _field(f['cost']!, 'Purchase price', number: true),
              _field(f['price']!, 'Sale price', number: true),
              _field(f['qty']!, 'Quantity received', number: true),
              _field(f['reorder_level']!, 'Reorder level (optional)', number: true),
              _field(f['tax_rate']!, 'Sales tax % (optional)', number: true),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('No expiry date'), value: noExpiry, onChanged: (v) => setState(() => noExpiry = v)),
              if (!noExpiry) _field(f['expiry_date']!, 'Expiry date', hint: 'YYYY-MM-DD'),
              if (message.isNotEmpty) Text(message),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Saving…' : 'Add to stock')),
        ],
      );
}

class _FbrDialog extends StatefulWidget {
  const _FbrDialog();
  @override
  State<_FbrDialog> createState() => _FbrDialogState();
}

class _FbrDialogState extends State<_FbrDialog> {
  final endpoint = TextEditingController();
  final posId = TextEditingController();
  final token = TextEditingController();
  String mode = 'off';
  bool busy = false;
  String message = '';

  @override
  void dispose() {
    endpoint.dispose();
    posId.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // The server replaces all saved values, so blanks would wipe them.
    if (endpoint.text.trim().isEmpty || posId.text.trim().isEmpty) {
      setState(() => message = 'Enter the FBR address and POS ID. Saving replaces what is on the website.');
      return;
    }
    setState(() => busy = true);
    try {
      await SyncService.instance.apiPost('/api/fbr', {'mode': mode, 'endpoint': endpoint.text.trim(), 'pos_id': posId.text.trim(), 'token': token.text.trim()});
      if (mounted) setState(() => message = 'Saved.');
    } catch (e) {
      if (mounted) setState(() => message = '$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('FBR connection'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Keep this Off until FBR or your licensed integrator has given you the details and they have been tested. Saved values are not shown here.'),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'off', label: Text('Off')), ButtonSegment(value: 'live', label: Text('Live'))],
                selected: {mode},
                onSelectionChanged: (v) => setState(() => mode = v.first),
              ),
              const SizedBox(height: 12),
              _field(endpoint, 'FBR address (https://)'),
              _field(posId, 'POS ID'),
              _field(token, 'Token (blank keeps the saved one)', secret: true),
              if (message.isNotEmpty) Text(message),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Saving…' : 'Save')),
        ],
      );
}
