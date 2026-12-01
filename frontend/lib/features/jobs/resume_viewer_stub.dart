import 'dart:typed_data';

import 'package:flutter/material.dart';

class ResumeViewer extends StatelessWidget {
  const ResumeViewer({super.key, required this.bytes, required this.mime});
  final Uint8List bytes;
  final String mime;
  @override
  Widget build(BuildContext context) =>
      const Text('Resume loaded. Use Download resume to open the document.');
}
