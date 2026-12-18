import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../seeker/seeker_api.dart';

class XrayPage extends ConsumerStatefulWidget {
  const XrayPage({super.key, required this.entryId});
  final String entryId;

  @override
  ConsumerState<XrayPage> createState() => _XrayState();
}

class _XrayState extends ConsumerState<XrayPage> {
  Map? data;
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await ref
          .read(seekerApiProvider)
          .request('/logbook/${Uri.encodeComponent(widget.entryId)}/xray');
      if (mounted) setState(() => data = result as Map);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Your resume could not be opened. Please try again.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Resume X-ray'),
      // Opened from a pasted link there is nothing to pop, so go to the analysis.
      leading: BackButton(
        onPressed: () => context.canPop()
            ? context.pop()
            : context.go(
                '/seeker/analyse?analysis=${Uri.encodeComponent(widget.entryId)}',
              ),
      ),
    ),
    body: busy
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error!),
                TextButton(onPressed: load, child: const Text('Try again')),
              ],
            ),
          )
        : SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Check what the reader picked up before updating your resume.',
                ),
                for (final problem in data!['layout_problems'] as List)
                  Text('$problem'),
                if (data!['document'] != null)
                  const Text(
                    'DOCX layout preview is unavailable. Read the extracted text below, or download your document to check its original layout.',
                  ),
                if (data!['document'] != null)
                  TextButton(
                    onPressed: () async {
                      await FilePicker.saveFile(
                        fileName: 'resume.docx',
                        bytes: base64Decode(data!['document'] as String),
                      );
                    },
                    child: const Text('Download uploaded document'),
                  ),
                for (final page in data!['pages'] as List) ...[
                  Text(
                    data!['document'] == null
                        ? 'Page ${page['number']}'
                        : 'Document text (not paginated)',
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: page['image'] == null
                            ? const Text(
                                'Download the uploaded document to check its layout.',
                              )
                            : XrayImage(page: page as Map),
                      ),
                      const SizedBox(width: 24),
                      Expanded(child: SelectableText('${page['text']}')),
                    ],
                  ),
                  if (page['confidence'] != null)
                    Text(
                      'OCR confidence: ${((page['confidence'] as num) * 100).round()}%',
                    ),
                  for (final box in page['boxes'] as List)
                    Text(
                      'OCR: ${box['text']} (${((box['confidence'] as num) * 100).round()}%)',
                    ),
                ],
                const Text('Skill proof lines'),
                for (final proof in data!['proofs'] as List)
                  Text(
                    '${proof['skill']}: ${proof['page'] == null ? '' : 'Page ${proof['page']} · '}${proof['line']}',
                  ),
              ],
            ),
          ),
  );
}

class XrayImage extends StatelessWidget {
  const XrayImage({super.key, required this.page});
  final Map page;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Image.memory(
        base64Decode(page['image'] as String),
        width: double.infinity,
        errorBuilder: (_, _, _) => const Text('Preview unavailable.'),
      ),
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, size) => Stack(
            children: [
              for (final box in page['boxes'] as List)
                Positioned(
                  left: (box['x0'] as num).toDouble() * size.maxWidth,
                  top: (box['y0'] as num).toDouble() * size.maxHeight,
                  width:
                      ((box['x1'] as num) - (box['x0'] as num)).toDouble() *
                      size.maxWidth,
                  height:
                      ((box['y1'] as num) - (box['y0'] as num)).toDouble() *
                      size.maxHeight,
                  child: Tooltip(
                    message: '${box['text']}',
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.blue),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}
