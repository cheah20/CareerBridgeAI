import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<({String name, Uint8List bytes})?> pickPhoto(bool camera) async {
  final input = web.HTMLInputElement()..type = 'file';
  input.accept = 'image/jpeg,image/png,image/webp';
  if (camera) input.setAttribute('capture', 'environment');
  final done = Completer<({String name, Uint8List bytes})?>();
  input.onchange = ((web.Event event) {
    final file = input.files?.item(0);
    if (file == null) {
      done.complete(null);
      return;
    }
    if (file.size > 10 * 1024 * 1024) {
      done.completeError(StateError('Choose a photo smaller than 10 MB.'));
      return;
    }
    file.arrayBuffer().toDart.then((buffer) {
      done.complete((name: file.name, bytes: buffer.toDart.asUint8List()));
    }, onError: (Object error) => done.completeError(error));
  }).toJS;
  input.oncancel = ((web.Event event) => done.complete(null)).toJS;
  input.click();
  return done.future;
}
