import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// Pure-Dart scannable QR code renderer powered by `package:qr` with zero native deps.
class QrCodeBox extends StatelessWidget {
  final String data;
  final double size;
  final Color foregroundColor;
  final Color backgroundColor;

  const QrCodeBox({
    super.key,
    required this.data,
    this.size = 112,
    this.foregroundColor = const Color(0xFF111827),
    this.backgroundColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data.isEmpty ? 'ELVYNTRA' : data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: CustomPaint(
        painter: _QrPainter(qrImage: qrImage, color: foregroundColor),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage qrImage;
  final Color color;

  _QrPainter({required this.qrImage, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()..color = color;
    for (int y = 0; y < count; y++) {
      for (int x = 0; x < count; x++) {
        if (qrImage.isDark(y, x)) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.3, cell + 0.3), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => old.qrImage != qrImage || old.color != color;
}
