import 'package:flutter/services.dart';

Future<void> downloadTrends(String csv) =>
    Clipboard.setData(ClipboardData(text: csv));
