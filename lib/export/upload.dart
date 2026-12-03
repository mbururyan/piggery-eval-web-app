import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Asks the browser for one file and returns its name and bytes, or null
/// if the person closed the picker. The file is read in the browser only;
/// nothing is uploaded anywhere.
///
/// How: an invisible <input type="file">, clicked. Its "change" event
/// fires once a file is chosen; reading it gives the bytes.
Future<({String name, Uint8List bytes})?> pickFile({String accept = '.xlsx'}) {
  final done = Completer<({String name, Uint8List bytes})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';
  web.document.body?.appendChild(input);

  input.addEventListener(
    'change',
    (web.Event _) {
      final file = input.files?.item(0);
      input.remove();
      if (file == null) {
        done.complete(null);
        return;
      }
      file.arrayBuffer().toDart.then(
            (buf) => done.complete((name: file.name, bytes: buf.toDart.asUint8List())),
            onError: (Object e) => done.completeError(e),
          );
    }.toJS,
  );
  // Closing the picker without choosing fires "cancel" (modern browsers).
  input.addEventListener(
    'cancel',
    (web.Event _) {
      input.remove();
      if (!done.isCompleted) done.complete(null);
    }.toJS,
  );
  input.click();
  return done.future;
}