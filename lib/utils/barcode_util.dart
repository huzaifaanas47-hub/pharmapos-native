import 'dart:math';
import 'package:flutter/material.dart';

/// Pure-Dart EAN-13 / GTIN-14 barcode generator and vector CustomPainter widget.
/// Works 100% offline on Android & Windows with zero external dependencies.
class BarcodeUtil {
  static const _l = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
  static const _g = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
  static const _r = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];
  static const _parity = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];

  static String checkDigit(String first12) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(first12[i]) * (i.isEven ? 1 : 3);
    }
    return ((10 - (sum % 10)) % 10).toString();
  }

  /// Generates a valid 14-digit internal GTIN (`020...`) compatible with the PharmaPOS server.
  static String generateInternal() {
    final rng = Random.secure();
    final buf = StringBuffer('20');
    for (var i = 0; i < 10; i++) {
      buf.write(rng.nextInt(10));
    }
    final body = buf.toString();
    return '0$body${checkDigit(body)}';
  }

  static String? toEan13(String code) {
    var d = code.replaceAll(RegExp(r'\D'), '');
    if (d.length == 14 && d.startsWith('0')) d = d.substring(1);
    if (d.length == 12) d = '$d${checkDigit(d)}';
    if (d.length != 13) return null;
    return d;
  }

  static String? encodeBits(String code) {
    final ean = toEan13(code);
    if (ean == null) return null;
    final b = StringBuffer('101');
    final pat = _parity[int.parse(ean[0])];
    for (var i = 1; i <= 6; i++) {
      final d = int.parse(ean[i]);
      b.write(pat[i - 1] == 'L' ? _l[d] : _g[d]);
    }
    b.write('01010');
    for (var i = 7; i <= 12; i++) {
      b.write(_r[int.parse(ean[i])]);
    }
    b.write('101');
    return b.toString();
  }
}

class BarcodePreview extends StatelessWidget {
  final String code;
  final String? title;
  final String? price;
  final double height;

  const BarcodePreview({
    super.key,
    required this.code,
    this.title,
    this.price,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    final ean = BarcodeUtil.toEan13(code);
    final bits = ean == null ? null : BarcodeUtil.encodeBits(ean);
    if (bits == null || ean == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blueGrey.shade200),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null && title!.trim().isNotEmpty)
            Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 11.5),
            ),
          const SizedBox(height: 4),
          SizedBox(
            width: 210,
            height: height,
            child: CustomPaint(painter: _Ean13Painter(bits)),
          ),
          const SizedBox(height: 2),
          Text(
            ean,
            style: const TextStyle(color: Colors.black, fontFamily: 'monospace', fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1.5),
          ),
          if (price != null && price!.trim().isNotEmpty)
            Text(price!, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 11.5)),
        ],
      ),
    );
  }
}

class _Ean13Painter extends CustomPainter {
  final String bits;
  _Ean13Painter(this.bits);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    const quiet = 6;
    final total = bits.length + quiet * 2;
    final barW = size.width / total;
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
      canvas.drawRect(
        Rect.fromLTWH((x + quiet) * barW, 0, w * barW + 0.2, size.height),
        paint,
      );
      x += w;
    }
  }

  @override
  bool shouldRepaint(covariant _Ean13Painter oldDelegate) => oldDelegate.bits != bits;
}
