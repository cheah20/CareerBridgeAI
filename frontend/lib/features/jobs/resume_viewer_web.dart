import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class ResumeViewer extends StatefulWidget {
  const ResumeViewer({super.key, required this.bytes, required this.mime});
  final Uint8List bytes;
  final String mime;
  @override
  State<ResumeViewer> createState() => _ResumeViewerState();
}

class _ResumeViewerState extends State<ResumeViewer> {
  late final url = web.URL.createObjectURL(
    web.Blob([widget.bytes.toJS].toJS, web.BlobPropertyBag(type: widget.mime)),
  );
  @override
  void dispose() {
    web.URL.revokeObjectURL(url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame.title = 'Submitted resume';
      if (widget.mime == 'text/plain') frame.setAttribute('sandbox', '');
      frame.src = url;
      frame.style.width = '100%';
      frame.style.height = '100%';
      frame.style.border = '0';
    },
  );
}
