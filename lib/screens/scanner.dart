import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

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
    try {
      if (_server == null) {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
        _server!.listen((r) async {
          final q = r.uri.queryParameters;
          r.response.headers.contentType = ContentType.text;
          if (_fails >= 10 || q['pin'] != pin) {
            _fails++;
            r.response.statusCode = 403;
          } else if (q['ping'] == '1') {
            _fails = 0;
            r.response.write('Connected. Point the camera at a medicine barcode.');
          } else {
            r.response.write(await onCode?.call(q['code'] ?? '') ?? 'Open the counter on the PC');
          }
          await r.response.close();
        });
      }
      final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = nets.expand((n) => n.addresses).map((a) => a.address).where((a) => !a.startsWith('169.254.')).toList();
      if (ips.isEmpty) throw 'This PC is not on a network. Connect it to the Wi-Fi.';
      _fails = 0;
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Connect a phone scanner'),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('On the phone, open PharmaPOS, tap "Use as scanner" and point the camera at this code.', textAlign: TextAlign.center),
                const SizedBox(height: 14),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(12),
                  child: QrImageView(data: 'PPSCAN|${ips.join(',')}|$pin', size: 230, backgroundColor: Colors.white),
                ),
                const SizedBox(height: 14),
                SelectableText('Or type it in:\nPC address: ${ips.join(' or ')}\nCode: $pin', textAlign: TextAlign.center),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      await showDialog<void>(context: context, builder: (_) => AlertDialog(title: const Text('Connect a phone scanner'), content: Text('Could not start the scanner link: $e')));
    }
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
  String _status = 'Scan the QR code shown on the PC';
  bool _pairing = false;
  String _last = '';
  DateTime _at = DateTime(0);

  Future<void> _send(BarcodeCapture c) async {
    final code = c.barcodes.isEmpty ? null : c.barcodes.first.rawValue;
    if (code != null && code.startsWith('PPSCAN|')) return _pair(code);
    final now = DateTime.now();
    if (code == null || _pairing || _ip.text.isEmpty || (code == _last && now.difference(_at).inSeconds < 2)) return;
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

  /// Reads the PC's QR code and keeps the first of its addresses that answers.
  Future<void> _pair(String qr) async {
    final parts = qr.split('|');
    final now = DateTime.now();
    if (_pairing || parts.length < 3 || (qr == _last && now.difference(_at).inSeconds < 5)) return;
    _pairing = true;
    _last = qr;
    _at = now;
    if (mounted) setState(() => _status = 'Connecting to the PC…');
    var msg = 'PC not reached. Put the phone on the same Wi-Fi as the PC.';
    for (final ip in parts[1].split(',')) {
      try {
        final uri = Uri(scheme: 'http', host: ip, port: _port, queryParameters: {'pin': parts[2], 'ping': '1'});
        final r = await http.get(uri).timeout(const Duration(seconds: 3));
        if (r.statusCode != 200) continue;
        _ip.text = ip;
        _pin.text = parts[2];
        msg = r.body;
        HapticFeedback.mediumImpact();
        break;
      } catch (_) {}
    }
    _pairing = false;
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
