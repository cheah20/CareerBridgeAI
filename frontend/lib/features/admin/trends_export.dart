import 'package:flutter/services.dart';

// Outside the browser the CSV goes to the clipboard instead of a file.
Future<void> downloadCsv(String csv, String name) =>
    Clipboard.setData(ClipboardData(text: csv));

Future<void> downloadTrends(String csv) =>
    downloadCsv(csv, 'rejection-trends.csv');
