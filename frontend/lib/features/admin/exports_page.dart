import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../jobs/jobs_api.dart';
import '../recruiter/recruiter_parts.dart';
import 'trends_export.dart'
    if (dart.library.js_interop) 'trends_export_web.dart';

const exportKinds = [
  ('users', 'Users', 'Every account with its role, status and join date.'),
  ('companies', 'Companies', 'Company details and verification status.'),
  ('jobs', 'Jobs', 'All job posts with company, status and dates.'),
  ('applications', 'Applications', 'Each application with its job and stage.'),
  ('ai_usage', 'AI usage', 'AI helper runs with model calls and timings.'),
  (
    'job_reports',
    'Job reports',
    'Reports from job seekers and how they were handled.',
  ),
];

// Downloads one export; the backend also logs it for the system brain.
Future<int> downloadExport(
  WidgetRef ref,
  String path, {
  String? company,
}) async {
  final out =
      await ref.read(jobsApiProvider).call(path, company: company) as Map;
  await downloadCsv('${out['csv']}', '${out['file']}');
  return out['rows'] as int;
}

class ExportsPage extends ConsumerStatefulWidget {
  const ExportsPage({super.key});

  @override
  ConsumerState<ExportsPage> createState() => _ExportsState();
}

class _ExportsState extends ConsumerState<ExportsPage> {
  String? busy;
  final done = <String, String>{};

  Future<void> run(String kind) async {
    setState(() => busy = kind);
    try {
      final rows = await downloadExport(ref, '/admin/exports/$kind');
      done[kind] = 'Downloaded $rows ${rows == 1 ? 'row' : 'rows'}.';
    } catch (err) {
      done[kind] = errorText(err);
    }
    if (mounted) setState(() => busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          kicker: 'Admin',
          title: 'Reports & exports',
          subtitle: 'Download CSV files that open in Excel or Google Sheets. Each download is logged in the system brain.',
        ),
        for (final (kind, title, detail) in exportKinds)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.card),
            child: GlassCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(detail, style: TextStyle(color: t.textSub)),
                        if (done[kind] != null)
                          Text(
                            done[kind]!,
                            key: Key('export-$kind-result'),
                            style: TextStyle(color: t.textSub),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AvailableAction(
                    key: Key('export-$kind'),
                    label: busy == kind ? 'Preparing…' : 'Download CSV',
                    onPressed: busy == null ? () => run(kind) : null,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
