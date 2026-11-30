import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<void> downloadTrends(String csv) async {
  final blob = web.Blob(
    [csv.toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = 'rejection-trends.csv';
  link.click();
  web.URL.revokeObjectURL(url);
}
