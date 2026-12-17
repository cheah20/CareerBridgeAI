import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';
import '../../core/widgets/confirm.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/record_widgets.dart';

import '../../core/widgets/glass.dart';

Future<bool> confirmJobAction(
  BuildContext context,
  String title,
  String detail, {
  bool delete = false,
}) => confirmAction(
  context,
  title: title,
  detail: detail,
  action: delete ? 'Delete' : 'Confirm',
  delete: delete,
);

class JobDataView extends StatefulWidget {
  const JobDataView({
    super.key,
    required this.loading,
    this.error,
    this.header,
    required this.retry,
    required this.child,
    this.skeleton = false,
    this.bones = const ListBones(),
  });
  final bool loading;
  final String? error;
  final Widget? header;
  final VoidCallback retry;
  final Widget child;

  /// The page draws its own bones on the first load, so skip the bar then.
  final bool skeleton;

  /// First-load placeholder shaped like the page.
  final Widget bones;
  @override
  State<JobDataView> createState() => _JobDataViewState();
}

class _JobDataViewState extends State<JobDataView> {
  DateTime? _loadedAt;

  @override
  void didUpdateWidget(covariant JobDataView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loading && !widget.loading && widget.error == null) {
      _loadedAt = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.header != null) widget.header!,
      // first load: nothing for 1s, then bones (or the page's own bones)
      if (widget.loading && _loadedAt != null)
        const LinearProgressIndicator()
      else if (widget.loading && !widget.skeleton)
        Skeleton(widget.bones),
      if (widget.error != null) ...[
        Text(widget.error!),
        const Text('Not refreshed.'),
        if (_loadedAt != null)
          Text(
            'Last successful refresh: ${displayDate(_loadedAt!.toIso8601String())}',
          ),
        TextButton(
          onPressed: widget.loading ? null : widget.retry,
          child: const Text('Try again'),
        ),
      ],
      if (widget.error == null || _loadedAt != null)
        ExcludeFocus(
          excluding: widget.loading || widget.error != null,
          child: AbsorbPointer(
            absorbing: widget.loading || widget.error != null,
            child: widget.child,
          ),
        ),
    ],
  );
}

String words(dynamic value) => '${value ?? ''}'.replaceAll('_', ' ');

// where a skill's proof came from; older reports did not store it
String? evidenceSource(Map skill) => skill['proof'] == null
    ? null
    : '${skill['source'] ?? (skill['proof_source'] == 'candidate_reply' ? 'Candidate reply' : 'Resume')}';

const closeMatchHint = 'Worded differently in the resume. Check it yourself.';

// a resume line that may show a missing skill in other words; it stays missing
class CloseMatchNote extends StatelessWidget {
  const CloseMatchNote({super.key, required this.related, this.short = false});
  final Map related;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final line = "'${related['text'] ?? ''}'";
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(
          color: StatusPalette.mutedText.withValues(alpha: .4),
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Missing - close match',
        style: TextStyle(fontSize: 12, color: StatusPalette.mutedText),
      ),
    );
    return Tooltip(
      message: short ? '$closeMatchHint\n$line' : closeMatchHint,
      child: short
          ? chip
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                chip,
                const SizedBox(height: 4),
                Text(
                  line,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontStyle: FontStyle.italic,
                    color: StatusPalette.secondaryText,
                  ),
                ),
                Text(
                  '${related['where'] ?? 'Resume'} · not counted as shown',
                  style: const TextStyle(
                    fontSize: 12,
                    color: StatusPalette.mutedText,
                  ),
                ),
              ],
            ),
    );
  }
}

const jobLabels = {
  'id': 'Record reference',
  'title': 'Job title',
  'description': 'Description',
  'location': 'Location',
  'work_type': 'Work type',
  'work_mode': 'Work mode',
  'experience_level': 'Experience level',
  'required_skills': 'Required skills',
  'education_requirement': 'Education requirement',
  'industry': 'Industry',
  'full_time': 'Full time',
  'part_time': 'Part time',
  'contract': 'Contract',
  'internship': 'Internship',
  'temporary': 'Temporary',
  'on_site': 'On-site',
  'hybrid': 'Hybrid',
  'remote': 'Remote',
  'entry': 'Entry',
  'junior': 'Junior',
  'mid': 'Mid',
  'senior': 'Senior',
  'lead': 'Lead',
};

String fieldLabel(dynamic key) {
  final known = jobLabels[key];
  if (known != null) return known;
  final label = words(key);
  return label.isEmpty
      ? 'Not provided'
      : '${label[0].toUpperCase()}${label.substring(1)}';
}

Widget recordText(Map row, Iterable<String> fields) => KeyFactsGrid(
  facts: {
    for (final key in fields)
      if (row[key] != null)
        fieldLabel(key): switch (key) {
          'interview_at' => displayDate(row[key]),
          'interview_mode' => fieldLabel(row[key]),
          _ => row[key],
        },
  },
);

Widget reportText(dynamic value) {
  if (value is Map) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in value.entries) ...[
          Text(
            fieldLabel('${entry.key}'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          reportText(entry.value),
        ],
      ],
    );
  }
  if (value is List) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final item in value) reportText(item)],
    );
  }
  return SelectableText(words(value));
}

String displayDate(dynamic value, {DateTime Function(DateTime)? localize}) {
  if (value == null || '$value'.isEmpty) return 'Not recorded';
  final text = '$value';
  final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text);
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return 'Date unavailable';
  if (dateOnly &&
      '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}' !=
          text) {
    return 'Date unavailable';
  }
  final date = dateOnly
      ? parsed
      : (localize ?? (date) => date.toLocal())(parsed);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final day = '${date.day} ${months[date.month - 1]} ${date.year}';
  if (dateOnly) return day;
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  return '$day, $hour:${date.minute.toString().padLeft(2, '0')} ${date.hour < 12 ? 'am' : 'pm'}';
}

class FactsCard extends StatelessWidget {
  const FactsCard({super.key, required this.facts});
  final Map<String, dynamic> facts;

  @override
  Widget build(BuildContext context) =>
      GlassCard(child: KeyFactsGrid(facts: facts));
}

Widget statusChip(dynamic status) {
  const labels = {
    'open': 'Open',
    'investigating': 'Investigating',
    'resolved': 'Resolved',
    'active': 'Active',
    'disabled': 'Disabled',
    'completed': 'Completed',
    'done': 'Completed',
    'running': 'Running',
    'failed': 'Failed',
    'paused_for_approval': 'Waiting for approval',
    'paused': 'Paused',
    'ok': 'Completed',
    'applied': 'Applied',
    'under_review': 'Under review',
    'shortlisted': 'Shortlisted',
    'interview': 'Interview',
    'offer': 'Offer',
    'hired': 'Hired',
    'rejected': 'Rejected',
    'withdrawn': 'Withdrawn',
    'pending': 'Awaiting review',
    'pending_review': 'Awaiting review',
    'verified': 'Verified',
    're_review': 'Awaiting another review',
    'draft': 'Draft',
    'published': 'Published',
    'closed': 'Closed',
  };
  return StatusChip(label: labels[status] ?? 'Status unavailable');
}

class JobEmptyState extends StatelessWidget {
  const JobEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.sectionHeading),
        const SizedBox(height: 6),
        Text(message),
        ?action,
      ],
    ),
  );
}
