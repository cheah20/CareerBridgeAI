import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../jobs/job_widgets.dart' show displayDate;
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/faq.dart';
import '../../app/theme/glass_tokens.dart';
import '../jobs/jobs_api.dart';
import 'fathiyah_parts.dart';

final _reportsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async => await ref.watch(jobsApiProvider).call('/bug-reports') as List,
  retry: (_, _) => null,
);

class SeekerSupportPage extends ConsumerStatefulWidget {
  const SeekerSupportPage({super.key});

  @override
  ConsumerState<SeekerSupportPage> createState() => _SeekerSupportPageState();
}

class _SeekerSupportPageState extends ConsumerState<SeekerSupportPage> {
  final form = GlobalKey<FormState>();
  final subject = TextEditingController();
  final message = TextEditingController();
  bool sending = false;
  String? result;

  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      result = null;
    });
    try {
      await ref
          .read(jobsApiProvider)
          .call(
            '/bug-reports',
            method: 'POST',
            body: {
              'severity': 'medium',
              'subject': subject.text.trim(),
              'description': message.text.trim(),
            },
          );
      if (!mounted) return;
      subject.clear();
      message.clear();
      ref.invalidate(_reportsProvider);
      setState(() => result = 'Your report was submitted successfully.');
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              result = 'Your report could not be submitted. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget report(Map row) {
    final (label, color, fill) = switch (row['status']) {
      'open' => ('Pending', SeekerColors.amber, SeekerColors.amberFill),
      'investigating' => (
        'In progress',
        SeekerColors.accent,
        SeekerColors.blueFill,
      ),
      'resolved' ||
      'closed' => ('Resolved', SeekerColors.green, SeekerColors.greenFill),
      _ => (
        'Status unavailable',
        GlassTokens.of(context).textSub,
        GlassTokens.of(context).row,
      ),
    };
    final note = row['admin_note'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeekerColors.smallGap,
      children: [
        const Divider(),
        Wrap(
          spacing: SeekerColors.smallGap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              row['subject'] as String? ?? 'Reported problem',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            seekerTag(label, color, fill),
          ],
        ),
        FathiyahMuted("Submitted: ${displayDate(row['created_at'])}"),
        Text('${row['description']}'),
        if (note != null && note.trim().isNotEmpty)
          Container(
            width: double.infinity,
            color: GlassTokens.of(context).row,
            padding: const EdgeInsets.all(SeekerColors.inset),
            child: Text('Admin response\n$note'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FathiyahFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeekerColors.gap,
      children: [
        const PageHeader(
          kicker: '',
          title: 'Contact Admin',
          subtitle: 'Need help? Send a report to the CareerBridge admin team.',
        ),
        FathiyahCard(
          title: 'Submit a Report',
          children: [
            const FathiyahMuted(
              'Describe your issue or question. Leave out private information.',
            ),
            Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: SeekerColors.smallGap,
                children: [
                  TextFormField(
                    controller: subject,
                    enabled: !sending,
                    maxLength: 160,
                    decoration: const InputDecoration(
                      labelText: 'Subject',
                      hintText: 'e.g. Unable to upload resume',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a subject.'
                        : null,
                  ),
                  TextFormField(
                    controller: message,
                    enabled: !sending,
                    minLines: 6,
                    maxLines: 6,
                    maxLength: 4000,
                    decoration: const InputDecoration(
                      labelText: 'Message',
                      hintText: 'Explain your issue or question here',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a message.'
                        : null,
                  ),
                  FilledButton(
                    onPressed: sending ? null : submit,
                    child: const Text('Submit Report'),
                  ),
                  if (result != null)
                    Semantics(liveRegion: true, child: Text(result!)),
                ],
              ),
            ),
            const FathiyahMuted(
              'Screenshot attachments are unavailable for privacy.',
            ),
          ],
        ),
        FathiyahCard(
          title: 'Previous Reports',
          children: [
            const FathiyahMuted(
              'View the status and updates of your previously submitted reports.',
            ),
            ...ref
                .watch(_reportsProvider)
                .when(
                  loading: () => [const LinearProgressIndicator()],
                  error: (_, _) => [
                    TextButton(
                      onPressed: () => ref.invalidate(_reportsProvider),
                      child: const Text('Reports are unavailable. Try again'),
                    ),
                  ],
                  data: (rows) => rows.isEmpty
                      ? [const FathiyahMuted('You have no previous reports.')]
                      : rows.cast<Map>().map(report).toList(),
                ),
          ],
        ),
        // This page always uses the light Fathiyah palette, so the list does too.
        // Faq reads only GlassTokens, so swapping the extensions is safe here.
        Theme(
          data: Theme.of(context).copyWith(extensions: [GlassTokens.paper]),
          child: const Faq(seekerFaq),
        ),
      ],
    ),
  );
}
