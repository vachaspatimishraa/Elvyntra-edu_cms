import 'dart:typed_data';
import 'pdf_opener_stub.dart'
    if (dart.library.io) 'pdf_opener_io.dart'
    if (dart.library.js_interop) 'pdf_opener_web.dart';

/// Opens PDF bytes directly in the platform viewer instead of the print dialog.
Future<void> openPdfBytes(Uint8List bytes, String fileName) {
  final trimmed = fileName.trim();
  final base = trimmed.isEmpty ? 'document.pdf' : trimmed;
  final sanitized = base
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), '_');
  final cleanName = sanitized.toLowerCase().endsWith('.pdf') ? sanitized : '$sanitized.pdf';
  return openPdfBytesImpl(bytes, cleanName);
}
