import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

/// Windows fetches root certificates only when a browser first needs one, so Dart can fail with
/// CERTIFICATE_VERIFY_FAILED on a healthy server. The app carries the public (Mozilla) roots itself.
/// Verification stays fully on.
Future<void> trustPublicRoots() async {
  final pem = await rootBundle.loadString('assets/cacert.pem');
  addRoots(SecurityContext.defaultContext, pem);
}

int addRoots(SecurityContext context, String pem) {
  var added = 0;
  final blocks = RegExp(r'-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----');
  for (final m in blocks.allMatches(pem)) {
    try {
      context.setTrustedCertificatesBytes(utf8.encode(m.group(0)!));
      added++;
    } on TlsException {
      // Already trusted by the system.
    }
  }
  return added;
}
