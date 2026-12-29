import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';

const _port = 8765;

/// Pulls the GTIN out of a GS1 DataMatrix; other codes pass through.
String cleanCode(String raw) {
  final s = raw.replaceAll(RegExp(r'[\x1D()]|^\]d2'), '').trim();
  final m = RegExp(r'^01(\d{14})').firstMatch(s);
  return m == null ? s : m.group(1)!;
}

/// PC side: receives scans from a phone on the same Wi-Fi. No internet needed.
class ScanHost {
  static Future<String> Function(String code)? onCode;
  static HttpServer? _server;
  static final pin = '${100000 + Random.secure().nextInt(900000)}';
  static int _fails = 0;

  static Future<void> show(BuildContext context) async {
    String body;
    try {
      if (_server == null) {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
        _server!.listen((r) async {
          final q = r.uri.queryParameters;
          if (_fails >= 10 || q['pin'] != pin) {
            _fails++;
            r.response.statusCode = 403;
          } else {
            r.response.write(await onCode?.call(q['code'] ?? '') ?? 'Open the counter on the PC');
          }
          await r.response.close();
        });
      }
      final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = nets.expand((n) => n.addresses).map((a) => a.address).join('\n');
      body = 'On the old phone, open PharmaPOS and tap "Use as scanner".\n\nPC address:\n$ips\n\nCode: $pin';
    } catch (e) {
      body = 'Could not start the scanner link: $e';
    }
    if (!context.mounted) return;
    await showDialog<void>(context: context, builder: (_) => AlertDialog(title: const Text('Connect a phone scanner'), content: SelectableText(body)));
  }
}

/// Phone side: camera scanner that sends each code to the PC.
class PhoneScannerPage extends StatefulWidget {
  const PhoneScannerPage({super.key});
  @override
  State<PhoneScannerPage> createState() => _PhoneScannerPageState();
}

class _PhoneScannerPageState extends State<PhoneScannerPage> {
  final _ip = TextEditingController();
  final _pin = TextEditingController();
  String _status = 'Enter the PC address and code, then scan';
  String _last = '';
  DateTime _at = DateTime(0);

  Future<void> _send(BarcodeCapture c) async {
    final code = c.barcodes.isEmpty ? null : c.barcodes.first.rawValue;
    final now = DateTime.now();
    if (code == null || _ip.text.isEmpty || (code == _last && now.difference(_at).inSeconds < 2)) return;
    _last = code;
    _at = now;
    String msg;
    try {
      final uri = Uri(scheme: 'http', host: _ip.text.trim(), port: _port, queryParameters: {'pin': _pin.text.trim(), 'code': code});
      final r = await http.get(uri).timeout(const Duration(seconds: 4));
      msg = r.statusCode == 200 ? r.body : 'Wrong code. Check it on the PC.';
      HapticFeedback.mediumImpact();
    } catch (_) {
      msg = 'PC not reached. Use the same Wi-Fi and check the address.';
      _last = '';
    }
    if (mounted) setState(() => _status = msg);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Phone scanner')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: TextField(controller: _ip, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'PC address'))),
              const SizedBox(width: 8),
              SizedBox(width: 110, child: TextField(controller: _pin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code'))),
            ]),
          ),
          Expanded(child: MobileScanner(onDetect: _send)),
          Padding(padding: const EdgeInsets.all(20), child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        ]),
      );
}
