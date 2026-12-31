import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<void> downloadCsv(String csv, String name) async {
  final blob = web.Blob(
    [csv.toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  link.click();
  web.URL.revokeObjectURL(url);
}

Future<void> downloadTrends(String csv) =>
    downloadCsv(csv, 'rejection-trends.csv');
