import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
const _latest = 'https://api.github.com/repos/huzaifaanas47-hub/pharmapos-native/releases/latest';

bool _newer(String a, String b) {
  final x = a.split('.').map(int.parse).toList(), y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

/// Asks GitHub for a newer release. [manual] also reports "no update" and errors.
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  void say(String m) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));
  }

  if (appVersion == 'dev') return;
  try {
    final r = await http.get(Uri.parse(_latest)).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw 'server said ${r.statusCode}';
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    final version = RegExp(r'\d+\.\d+\.\d+').stringMatch('${data['tag_name']}');
    if (version == null || !_newer(version, appVersion)) {
      if (manual) say('You have the latest version ($appVersion)');
      return;
    }
    final name = Platform.isWindows ? 'PharmaPOS-Setup.exe' : 'PharmaPOS-Android.apk';
    final asset = (data['assets'] as List).firstWhere((a) => a['name'] == name);
    final url = Uri.parse(asset['browser_download_url'] as String);
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Version $version is ready'),
        content: Text(Platform.isWindows ? 'The app will close, install and reopen. Finish any open bill first.' : 'The new APK will download. Open it to install.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Later')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Update now')),
        ],
      ),
    );
    if (yes != true) return;
    if (!Platform.isWindows) {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) say('Could not open the download');
      return;
    }
    say('Downloading update…');
    final res = await http.get(url);
    if (res.statusCode != 200 || res.bodyBytes.length != asset['size']) throw 'download incomplete';
    final file = File('${Directory.systemTemp.path}\\$name');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    await Process.start(file.path, ['/SILENT', '/CLOSEAPPLICATIONS'], mode: ProcessStartMode.detached);
    exit(0);
  } catch (e) {
    if (manual) say('Update failed: $e');
  }
}
