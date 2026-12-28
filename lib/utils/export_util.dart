import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'barcode_util.dart';

/// Pure-Dart offline exporter for printable HTML receipts, barcode sticker sheets,
/// CSV registers, and JSON backups (works cleanly on both Windows PC & Android).
class ExportUtil {
  static Future<Directory> _exportDir() async {
    try {
      final dl = await getDownloadsDirectory();
      if (dl != null) {
        final d = Directory(p.join(dl.path, 'PharmaPOS'));
        await d.create(recursive: true);
        return d;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(docs.path, 'PharmaPOS'));
    await d.create(recursive: true);
    return d;
  }

  static Future<String> saveFile(String filename, String contents, {bool openOnWindows = false}) async {
    final dir = await _exportDir();
    final file = File(p.join(dir.path, filename));
    await file.writeAsString(contents);
    if (openOnWindows && Platform.isWindows) {
      try {
        await Process.run('cmd', ['/c', 'start', '', file.path]);
      } catch (_) {}
    }
    return file.path;
  }

  static String csvEscape(dynamic v) {
    final s = (v ?? '').toString().replaceAll('"', '""');
    return '"$s"';
  }

  static String toCsv(List<String> headers, List<List<dynamic>> rows) {
    final buf = StringBuffer()..writeln(headers.map(csvEscape).join(','));
    for (final r in rows) {
      buf.writeln(r.map(csvEscape).join(','));
    }
    return buf.toString();
  }

  static Future<String> printReceiptHtml({
    required String storeName,
    required String address,
    required String phone,
    required String footer,
    required String invoiceNo,
    required String dateStr,
    required String customerName,
    required String paymentMethod,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    required double discount,
    required double total,
    required double paid,
    required double change,
    String widthMm = '80',
  }) async {
    final rows = items.map((it) {
      final name = _esc(it['name'] ?? 'Item');
      final qty = '${it['qty']}x ${it['unit']}';
      final amt = ((it['line_total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2);
      return '<tr><td><b>$name</b><br><small>$qty</small></td><td style="text-align:right;white-space:nowrap">$amt</td></tr>';
    }).join('\n');

    final html = '''<!doctype html>
<html><head><meta charset="utf-8"><title>Receipt $invoiceNo</title>
<style>
  body{font-family:monospace;margin:0;padding:12px;width:${widthMm}mm;color:#000;font-size:12px}
  h2{margin:0;text-align:center;font-size:16px}
  .sub{text-align:center;font-size:10.5px;margin:2px 0 8px}
  table{width:100%;border-collapse:collapse;margin:8px 0}
  td{padding:4px 0;border-bottom:1px dashed #999;vertical-align:top}
  .tot{font-size:15px;font-weight:bold;border-top:2px solid #000;border-bottom:2px solid #000;padding:6px 0;display:flex;justify-content:space-between}
  .foot{text-align:center;margin-top:10px;font-size:11px}
  @media print{.noprint{display:none}body{padding:0}}
</style></head>
<body>
  <h2>${_esc(storeName)}</h2>
  <div class="sub">${_esc(address)}<br>${_esc(phone)}</div>
  <div>Invoice: <b>${_esc(invoiceNo)}</b><br>Date: ${_esc(dateStr)}<br>Customer: ${_esc(customerName)}<br>Payment: ${_esc(paymentMethod)}</div>
  <table>$rows</table>
  <div>Subtotal: Rs. ${subtotal.toStringAsFixed(2)}</div>
  ${discount > 0 ? '<div>Discount: -Rs. ${discount.toStringAsFixed(2)}</div>' : ''}
  <div class="tot"><span>TOTAL</span><span>Rs. ${total.toStringAsFixed(2)}</span></div>
  <div>Paid: Rs. ${paid.toStringAsFixed(2)} &nbsp; Change: Rs. ${change.toStringAsFixed(2)}</div>
  <div class="foot">${_esc(footer)}</div>
  <button class="noprint" onclick="window.print()" style="margin-top:14px;width:100%;padding:10px;font-weight:bold">Print Receipt</button>
  <script>setTimeout(()=>window.print(),300);</script>
</body></html>''';
    return saveFile('receipt-${invoiceNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.html', html, openOnWindows: true);
  }

  static Future<String> printBarcodeLabelsHtml({
    required String storeName,
    required String itemName,
    required String code,
    required String priceLabel,
    required int qty,
    bool thermal = false,
  }) async {
    final ean = BarcodeUtil.toEan13(code) ?? code;
    final bits = BarcodeUtil.encodeBits(ean) ?? '';
    final quiet = 8;
    final total = bits.length + quiet * 2;
    final rects = StringBuffer();
    var x = 0;
    while (x < bits.length) {
      if (bits[x] != '1') {
        x++;
        continue;
      }
      var w = 1;
      while (x + w < bits.length && bits[x + w] == '1') {
        w++;
      }
      rects.write('<rect x="${x + quiet}" y="0" width="$w" height="36"/>');
      x += w;
    }
    final svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $total 50" style="width:100%;max-width:190px;height:auto;display:block;margin:0 auto">'
        '<g fill="#000">$rects</g>'
        '<text x="${total / 2}" y="47" font-family="monospace" font-size="11" font-weight="bold" text-anchor="middle" fill="#000" letter-spacing="1.2">$ean</text>'
        '</svg>';
    final cards = List.generate(
      qty,
      (_) => '<div class="lbl"><div class="shop">${_esc(storeName)}</div><div class="name">${_esc(itemName)}</div>$svg${priceLabel.isNotEmpty ? '<div class="price">${_esc(priceLabel)}</div>' : ''}</div>',
    ).join('\n');

    final html = '''<!doctype html>
<html><head><meta charset="utf-8"><title>Barcode Labels - ${_esc(itemName)}</title>
<style>
  *{box-sizing:border-box}
  body{font-family:system-ui,sans-serif;margin:0;padding:12px;background:#fff;color:#000}
  .grid{display:${thermal ? 'flex;flex-direction:column;align-items:center' : 'grid;grid-template-columns:repeat(3,1fr)'};gap:5mm}
  .lbl{border:1px dashed #94a3b8;padding:5px 7px;text-align:center;break-inside:avoid;${thermal ? 'width:50mm;' : ''}}
  .shop{font-size:9px;font-weight:700;text-transform:uppercase;color:#475569}
  .name{font-size:11px;font-weight:700;margin:2px 0 3px}
  .price{font-size:10.5px;font-weight:800;margin-top:2px}
  @media print{.noprint{display:none}body{padding:2mm}}
</style></head><body>
<button class="noprint" onclick="window.print()" style="margin-bottom:12px;padding:10px 18px;font-weight:bold">Print $qty Label(s)</button>
<div class="grid">$cards</div>
<script>setTimeout(()=>window.print(),300);</script>
</body></html>''';
    return saveFile('labels-$ean.html', html, openOnWindows: true);
  }

  static String _esc(dynamic v) => (v ?? '').toString().replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}
