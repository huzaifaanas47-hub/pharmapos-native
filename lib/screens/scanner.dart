import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/sync_service.dart';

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
  static Timer? _timer;
  static bool _polling = false;

  static String? get _relay {
    final base = SyncService.instance.serverUrl.replaceFirst(RegExp(r'(/index\.php)?/*$'), '');
    return base.startsWith('https://') ? '$base/scan_relay.php' : null;
  }

  /// Starts polling the relay. Without [create], only if a phone was linked before.
  static Future<String?> startRelay({bool create = false}) async {
    final url = _relay;
    if (url == null) return null;
    final p = await SharedPreferences.getInstance();
    var code = p.getString('relay_pin');
    if (code == null) {
      if (!create) return null;
      final rnd = Random.secure();
      code = List.generate(12, (_) => rnd.nextInt(10)).join();
    }
    final uri = Uri.parse(url).replace(queryParameters: {'pin': code, 'poll': '1'});
    try {
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200 || jsonDecode(res.body) is! List) return null;
    } catch (_) {
      return null; // relay file not uploaded, or offline
    }
    await p.setString('relay_pin', code);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
      if (_polling || onCode == null) return;
      _polling = true;
      try {
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        for (final c in jsonDecode(res.body) as List) {
          await onCode?.call('$c');
        }
      } catch (_) {}
      _polling = false;
    });
    return 'pharmapos://link?pin=$code&url=${Uri.encodeComponent(url)}';
  }

  static Future<void> show(BuildContext context) async {
    String body;
    String? qr;
    final online = await startRelay(create: true);
    try {
      if (online != null) {
        qr = online;
        body = 'On the phone, open the scanner and scan this QR. It works on any network. Keep the counter open.';
      } else {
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
      body = 'On the old phone, open PharmaPOS and tap "Use as scanner".\n\nPC address:\n$ips\n\nCode: $pin\n\nSame Wi-Fi only. For any network, sign in with your https server and upload scan_relay.php to it.';
      }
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

/// Android start mode: 'pos', 'scan', or null before the user chooses.
final appMode = ValueNotifier<String?>(null);

Future<void> setMode(String mode) async {
  appMode.value = mode;
  await (await SharedPreferences.getInstance()).setString('app_mode', mode);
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
  /// The web app's own scanner: phone.php#token, JSON POST.
  static bool _isWeb(String host) => host.startsWith('https://') && Uri.parse(host).path.endsWith('/phone.php');

  Future<String> _postWeb(String host, String token, String code) async {
    final r = await http
        .post(Uri.parse(host), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'token': token, 'code': code}))
        .timeout(const Duration(seconds: 10));
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    if (data['ok'] != true) return '${data['error']}';
    final p = await SharedPreferences.getInstance();
    await p.setString('scan_host', host);
    await p.setString('scan_pin', token);
    return code.isEmpty ? 'Connected to website. Scan a medicine.' : 'Sent: $code';
  }

  Future<void> _linkWeb(Uri qr) async {
    if (_linking) return;
    _linking = true;
    String msg;
    try {
      if (qr.scheme != 'https') throw 'The website must use https';
      final host = qr.removeFragment().toString();
      _ip.text = host;
      _pin.text = qr.fragment;
      msg = await _postWeb(host, qr.fragment, '');
    } catch (e) {
      msg = 'Website not reached: $e';
    }
    _linking = false;
    if (mounted) setState(() => _status = msg);
  }

  Future<void> _link(Uri qr) async {
    if (_linking) return;
    _linking = true;
    final pin = qr.queryParameters['pin'] ?? '';
    final url = qr.queryParameters['url'];
    var msg = 'PC not reached. Use the same Wi-Fi and allow PharmaPOS in Windows Firewall.';
    if (url != null) msg = 'Server not reached. Check the internet and that the POS page is open.';
    for (final host in url != null ? [url] : (qr.queryParameters['hosts'] ?? '').split(',')) {
      try {
        final query = {'pin': pin, 'code': ''};
        final uri = url != null ? Uri.parse(url).replace(queryParameters: query) : Uri(scheme: 'http', host: host, port: _port, queryParameters: query);
        if (url != null && uri.scheme != 'https') break;
        final r = await http.get(uri).timeout(Duration(seconds: url != null ? 10 : 2));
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
    final web = code == null ? null : Uri.tryParse(code);
    if (web != null && web.path.endsWith('/phone.php') && web.fragment.isNotEmpty) return _linkWeb(web);
    if (code == null || _ip.text.isEmpty || (code == _last && now.difference(_at).inSeconds < 2)) return;
    _last = code;
    _at = now;
    String msg;
    try {
      final host = _ip.text.trim();
      if (_isWeb(host)) {
        msg = await _postWeb(host, _pin.text.trim(), code);
        HapticFeedback.mediumImpact();
        if (mounted) setState(() => _status = msg);
        return;
      }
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
        appBar: AppBar(actions: [
          ValueListenableBuilder<String?>(
            valueListenable: appMode,
            builder: (context, mode, _) => TextButton(
              onPressed: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                setMode(mode == 'scan' ? 'pos' : 'scan');
              },
              child: Text(mode == 'scan' ? 'Full POS' : 'Scanner only'),
            ),
          ),
        ], title: const Text('Phone scanner')),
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
