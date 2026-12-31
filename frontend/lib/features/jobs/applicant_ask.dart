import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../recruiter/recruiter_parts.dart';
import 'jobs_api.dart';

const askIdeas = [
  'Which required skills have proof in the resume?',
  'What projects show teamwork?',
  'What should I ask about in the interview?',
];

class ApplicantAsk extends ConsumerStatefulWidget {
  const ApplicantAsk({super.key, required this.applicationId});
  final String applicationId;

  @override
  ConsumerState<ApplicantAsk> createState() => _ApplicantAskState();
}

class _ApplicantAskState extends ConsumerState<ApplicantAsk> {
  final question = TextEditingController();
  final answers = <(String, Map)>[];
  bool busy = false;
  String? error;

  @override
  void dispose() {
    question.dispose();
    super.dispose();
  }

  Future<void> ask([String? text]) async {
    final q = (text ?? question.text).trim();
    if (q.length < 3 || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final out =
          await ref
                  .read(jobsApiProvider)
                  .call(
                    '/recruiter/applications/${widget.applicationId}/ask',
                    method: 'POST',
                    body: {'question': q},
                    company: ref.read(companySelectionProvider),
                  )
              as Map;
      question.clear();
      answers.insert(0, (q, out));
    } catch (err) {
      error = errorText(err);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Ask about this applicant'),
          Text(
            'Answers come only from the resume and skill evidence, with the exact lines quoted. '
            'The assistant never recommends a decision.',
            style: TextStyle(color: t.textSub),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final idea in askIdeas)
                ActionChip(
                  label: Text(idea),
                  onPressed: busy ? null : () => ask(idea),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('ask-question'),
            controller: question,
            maxLength: 500,
            enabled: !busy,
            decoration: const InputDecoration(
              labelText: 'Your question',
              counterText: '',
            ),
            onSubmitted: (_) => ask(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AvailableAction(
              label: busy ? 'Reading the resume…' : 'Ask',
              primary: true,
              onPressed: busy ? null : ask,
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error!, style: TextStyle(color: t.danger)),
          ],
          for (final (q, a) in answers) ...[
            const Divider(height: 24),
            Text(q, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              a['found'] == true
                  ? '${a['answer']}'
                  : 'Not found in the resume or evidence. ${a['answer']}',
            ),
            for (final quote in (a['quotes'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '“$quote”',
                  style: TextStyle(
                    color: t.textSub,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            if ((a['dropped'] ?? 0) > 0)
              Text(
                '${a['dropped']} quote(s) were removed because they were not in the resume.',
                style: TextStyle(color: t.textSub, fontSize: 12),
              ),
          ],
        ],
      ),
    );
  }
}
