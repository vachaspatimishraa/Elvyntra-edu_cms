import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

class StudentQrBox extends StatelessWidget {
  final String data;
  final double size;

  const StudentQrBox({super.key, required this.data, this.size = 96});

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data.isEmpty ? 'STUDENT-ID' : data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: CustomPaint(painter: _QrPainter(qrImage)),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage qrImage;
  _QrPainter(this.qrImage);

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()..color = Colors.black;
    for (int r = 0; r < count; r++) {
      for (int c = 0; c < count; c++) {
        if (qrImage.isDark(r, c)) {
          canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.qrImage != qrImage;
}
