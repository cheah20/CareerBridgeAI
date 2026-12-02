import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../jobs/job_widgets.dart';
import 'testing_api.dart';

class WritingSection extends ConsumerStatefulWidget {
  const WritingSection({super.key, required this.entryId});
  final String entryId;

  @override
  ConsumerState<WritingSection> createState() => _WritingSectionState();
}

class _WritingSectionState extends ConsumerState<WritingSection> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _draft = TextEditingController();
  Map<String, dynamic>? _result;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(testingApiProvider)
          .writingDraft(widget.entryId, _title.text, _notes.text);
      if (!mounted) return;
      setState(() {
        _result = result;
        _draft.text = result['draft'] as String;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Your draft could not be prepared. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final receipt = _result?['receipt'] as Map?;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Writing draft for this job',
            style: Theme.of(context).textTheme.sectionHeading,
          ),
          const Text(
            'Make it your own before copying. Nothing is sent or saved to an application.',
          ),
          TextField(
            controller: _title,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Job title (optional)',
            ),
          ),
          TextField(
            controller: _notes,
            maxLength: 1500,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'A few lines about the job (optional)',
            ),
          ),
          FilledButton(
            onPressed: _busy ? null : _write,
            child: Text(_busy ? 'Preparing your draft...' : 'Write a draft'),
          ),
          if (_error != null) Text(_error!),
          if (_result != null) ...[
            TextField(
              controller: _draft,
              minLines: 6,
              maxLines: 14,
              decoration: const InputDecoration(labelText: 'Your draft'),
            ),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _draft.text));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Draft copied')));
                }
              },
              child: const Text('Copy'),
            ),
            Text(
              'Skills used: ${(_result!['skills_used'] as List).join(', ')}',
            ),
            for (final skill in _result!['missing_skills'] as List)
              Text(
                'The job asks for $skill. It is not in your resume yet, so the draft does not claim it.',
              ),
            if (receipt != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).dividerColor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${receipt['model_used'] == true ? 'AI-assisted preparation' : 'Prepared automatically'} · Writing helper',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${receipt['trigger']} · ${displayDate(receipt['finished_at'])}',
                    ),
                    Text('${receipt['next_decision']}'),
                    const Text(
                      'Source: your analysis and the job details you entered',
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
