import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    String? qr;
    try {
      if (_server == null) {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
        _server!.listen((r) async {
          final q = r.uri.queryParameters;
          if (_fails >= 10 || q['pin'] != pin) {
            _fails++;
            r.response.statusCode = 403;
          } else {
            final code = q['code'] ?? '';
            r.response.write(code.isEmpty ? 'Connected. Scan a medicine.' : await onCode?.call(code) ?? 'Open the counter on the PC');
          }
          await r.response.close();
        });
      }
      final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = nets.expand((n) => n.addresses).map((a) => a.address).join('\n');
      qr = 'pharmapos://link?pin=$pin&hosts=${ips.split('\n').join(',')}';
      body = 'On the old phone, open PharmaPOS and tap "Use as scanner".\n\nPC address:\n$ips\n\nCode: $pin';
    } catch (e) {
      body = 'Could not start the scanner link: $e';
    }
    if (!context.mounted) return;
    await showDialog<void>(context: context, builder: (_) => AlertDialog(title: const Text('Connect a phone scanner'), content: SizedBox(
      width: 300,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (qr != null) SizedBox(width: 220, height: 220, child: QrImageView(data: qr, backgroundColor: Colors.white)),
          const SizedBox(height: 12),
          SelectableText(body),
        ]),
      ),
    )));
  }
}

/// Phone counter: scan straight into this phone's bill.
class CameraScanPage extends StatefulWidget {
  const CameraScanPage({super.key, required this.onCode});
  final Future<String> Function(String code) onCode;
  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage> {
  String _status = 'Point the camera at a pack';
  String _last = '';
  DateTime _at = DateTime(0);
  bool _busy = false;

  Future<void> _read(BarcodeCapture c) async {
    final code = c.barcodes.isEmpty ? null : c.barcodes.first.rawValue;
    if (code == null || _busy) return;
    final now = DateTime.now();
    final same = code == _last && now.difference(_at).inMilliseconds < 1500;
    _last = code;
    _at = now; // a pack held in view counts once
    if (same) return;
    _busy = true;
    final msg = await widget.onCode(code);
    _busy = false;
    HapticFeedback.mediumImpact();
    if (mounted) setState(() => _status = msg);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scan to bill')),
        body: Column(children: [
          Expanded(child: ScanCamera(onDetect: _read)),
          Padding(padding: const EdgeInsets.all(16), child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18))),
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back to bill'))),
        ]),
      );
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
  String _status = 'Scan the QR code on the PC to connect';
  String _last = '';
  DateTime _at = DateTime(0);

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      _ip.text = p.getString('scan_host') ?? '';
      _pin.text = p.getString('scan_pin') ?? '';
    });
  }

  bool _linking = false;

  /// Reads the PC's QR code and picks the address that answers.
  Future<void> _link(Uri qr) async {
    if (_linking) return;
    _linking = true;
    final pin = qr.queryParameters['pin'] ?? '';
    var msg = 'PC not reached. Use the same Wi-Fi and allow PharmaPOS in Windows Firewall.';
    for (final host in (qr.queryParameters['hosts'] ?? '').split(',')) {
      try {
        final r = await http.get(Uri(scheme: 'http', host: host, port: _port, queryParameters: {'pin': pin, 'code': ''})).timeout(const Duration(seconds: 2));
        if (r.statusCode != 200) continue;
        _ip.text = host;
        _pin.text = pin;
        final p = await SharedPreferences.getInstance();
        await p.setString('scan_host', host);
        await p.setString('scan_pin', pin);
        msg = r.body;
        break;
      } catch (_) {}
    }
    _linking = false;
    if (mounted) setState(() => _status = msg);
  }

  Future<void> _send(BarcodeCapture c) async {
    final code = c.barcodes.isEmpty ? null : c.barcodes.first.rawValue;
    final now = DateTime.now();
    if (code != null && code.startsWith('pharmapos://link')) return _link(Uri.parse(code));
    if (code == null || _ip.text.isEmpty || (code == _last && now.difference(_at).inSeconds < 2)) return;
    _last = code;
    _at = now;
    String msg;
    try {
      final host = _ip.text.trim();
      final query = {'pin': _pin.text.trim(), 'code': code};
      final uri = host.startsWith('https://') ? Uri.parse(host).replace(queryParameters: query) : Uri(scheme: 'http', host: host, port: _port, queryParameters: query);
      final r = await http.get(uri).timeout(const Duration(seconds: 4));
      msg = r.statusCode == 200 ? r.body : 'Wrong code. Check it on the PC.';
      HapticFeedback.mediumImpact();
      if (r.statusCode == 200) {
        final p = await SharedPreferences.getInstance();
        await p.setString('scan_host', host);
        await p.setString('scan_pin', query['pin']!);
      }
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
              Expanded(child: TextField(controller: _ip, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'PC address or web link'))),
              const SizedBox(width: 8),
              SizedBox(width: 110, child: TextField(controller: _pin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code'))),
            ]),
          ),
          Expanded(child: ScanCamera(onDetect: _send)),
          Padding(padding: const EdgeInsets.all(20), child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        ]),
      );
}

/// Camera view that says why it failed and lets the user retry.
class ScanCamera extends StatefulWidget {
  const ScanCamera({super.key, required this.onDetect});
  final void Function(BarcodeCapture) onDetect;
  @override
  State<ScanCamera> createState() => _ScanCameraState();
}

class _ScanCameraState extends State<ScanCamera> {
  int _try = 0;

  @override
  Widget build(BuildContext context) => MobileScanner(
        key: ValueKey(_try),
        onDetect: widget.onDetect,
        errorBuilder: (context, error, child) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'Camera is blocked. Open phone Settings > Apps > PharmaPOS > Permissions and allow Camera.'
                    : 'Camera failed: ${error.errorCode.name} ${error.errorDetails?.message ?? ''}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => setState(() => _try++), child: const Text('Try again')),
            ]),
          ),
        ),
      );
}
