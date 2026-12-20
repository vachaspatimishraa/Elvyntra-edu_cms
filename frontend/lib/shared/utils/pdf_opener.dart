import 'dart:typed_data';
import 'pdf_opener_stub.dart'
    if (dart.library.io) 'pdf_opener_io.dart'
    if (dart.library.js_interop) 'pdf_opener_web.dart';

/// Opens PDF bytes directly in the platform viewer instead of the print dialog:
/// - On Android/iOS/Desktop: writes to temp storage and fires the native
///   app-chooser intent (`application/pdf`).
/// - On Web: opens the PDF blob in a new browser tab (no print dialog).
Future<void> openPdfBytes(Uint8List bytes, String fileName) {
  final cleanName = _sanitizePdfName(fileName);
  return openPdfBytesImpl(bytes, cleanName);
}

String _sanitizePdfName(String raw) {
  final trimmed = raw.trim();
  final base = trimmed.isEmpty ? 'document.pdf' : trimmed;
  final sanitized = base
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), '_');
  return sanitized.toLowerCase().endsWith('.pdf') ? sanitized : '$sanitized.pdf';
}
