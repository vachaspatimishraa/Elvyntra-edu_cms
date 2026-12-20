import 'dart:js_interop';
import 'dart:typed_data';
// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

Future<void> openPdfBytesImpl(Uint8List bytes, String fileName) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final opened = web.window.open(url, '_blank');
  if (opened == null) {
    // Popup blocked fallback: trigger clean file download instead of print dialog
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
  }
  Future<void>.delayed(const Duration(seconds: 60), () {
    web.URL.revokeObjectURL(url);
  });
}
