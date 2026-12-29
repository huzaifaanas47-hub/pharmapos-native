import 'package:flutter/material.dart';
import '../db/local_db.dart';
import '../services/sync_service.dart';
import '../theme.dart';

class ReturnDialog extends StatefulWidget {
  final Map<String, dynamic> sale;
  final String invoice;
  const ReturnDialog({super.key, required this.sale, required this.invoice});

  @override
  State<ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<ReturnDialog> {
  final _qty = TextEditingController(text: '1');
  final _reason = TextEditingController();
  final _pin = TextEditingController();
  List<Map<String, dynamic>> _lines = [];
  List<Map<String, dynamic>> _qps = [];
  Map<String, dynamic>? _line;
  int? _qp;
  bool _restock = true;
  bool _busy = true;
  String _error = '';

  int _int(Object? v) => int.tryParse('$v') ?? 0;
  int _left(Map<String, dynamic> l) => _int(l['qty_base']) - _int(l['returned_qty']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await SyncService.instance.fetchBill(widget.invoice);
      _lines = [for (final l in data['lines'] as List) Map<String, dynamic>.from(l as Map)].where((l) => _left(l) > 0).toList();
      _qps = [for (final q in data['qps'] as List) Map<String, dynamic>.from(q as Map)];
      _line = _lines.isEmpty ? null : _lines.first;
      if (_line == null) _error = 'Everything on this bill is already returned.';
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit() async {
    final line = _line!;
    final qty = _int(_qty.text);
    if (qty < 1 || qty > _left(line) || _reason.text.trim().isEmpty) {
      setState(() => _error = 'Enter a quantity from 1 to ${_left(line)} and a reason.');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final res = await SyncService.instance.sendReturn({
        'sale_item_id': _int(line['id']),
        'qty_base': qty,
        'reason': _reason.text.trim(),
        'restock': _restock,
        'returned_before': _int(line['returned_qty']),
        if (_qp != null) 'qp_id': _qp,
        if (_pin.text.isNotEmpty) 'pin': _pin.text,
      });
      final refund = res['refund'].toString();
      // The server has already saved the return. The local copy is only for the Returns list.
      await LocalDb.instance.recordReturn(
        saleUuid: widget.sale['client_uuid'].toString(),
        invoiceRef: widget.invoice,
        medicineId: 0,
        itemName: line['name'].toString(),
        qtyBase: qty,
        refund: double.tryParse(refund.split(' ').first.replaceAll(',', '')) ?? 0,
        reason: _reason.text.trim(),
        restock: false,
      );
      if (!mounted) return;
      showAppToast(context, 'Refund: Rs. $refund');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    return AlertDialog(
      title: Text('Return from ${widget.invoice}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (line != null) ...[
                DropdownButton<Map<String, dynamic>>(
                  isExpanded: true,
                  value: line,
                  items: [for (final l in _lines) DropdownMenuItem(value: l, child: Text('${l['name']} ${l['strength'] ?? ''} (${_left(l)} left)', overflow: TextOverflow.ellipsis))],
                  onChanged: _busy ? null : (v) => setState(() => _line = v),
                ),
                TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units to return')),
                const SizedBox(height: 8),
                TextField(controller: _reason, decoration: const InputDecoration(labelText: 'Reason')),
                CheckboxListTile(value: _restock, contentPadding: EdgeInsets.zero, title: const Text('Put back in stock'), onChanged: (v) => setState(() => _restock = v ?? false)),
                if (line['needs_pin'] == true) ...[
                  DropdownButton<int>(
                    isExpanded: true,
                    value: _qp,
                    hint: const Text('Qualified person'),
                    items: [for (final q in _qps) DropdownMenuItem(value: _int(q['id']), child: Text('${q['full_name']}'))],
                    onChanged: (v) => setState(() => _qp = v),
                  ),
                  TextField(controller: _pin, obscureText: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'PIN')),
                ],
              ],
              if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: const TextStyle(color: AppColors.bad))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
        FilledButton(onPressed: _busy || line == null ? null : _submit, child: const Text('Return and refund')),
      ],
    );
  }
}
