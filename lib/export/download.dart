import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Saves [bytes] as a file through the browser's normal download (it lands
/// in Downloads, or asks where, per the browser's settings).
///
/// How: wrap the bytes in a Blob, give it a temporary address, and click
/// an invisible link to that address with a `download` name. This is the
/// standard way for a web page to hand the user a file it made itself;
/// nothing is uploaded anywhere.
void downloadBytes(List<int> bytes, String fileName, {String mime = xlsxMime}) {
  final blob = web.Blob(
    <JSAny>[Uint8List.fromList(bytes).toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  // Firefox only follows a link that's actually in the page.
  web.document.body?.appendChild(link);
  link.click();
  link.remove();
  // Freed a moment later, not straight away: some browsers are still
  // reading the file when click() returns.
  Timer(const Duration(seconds: 10), () => web.URL.revokeObjectURL(url));
}