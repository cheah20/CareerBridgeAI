import 'package:flutter/material.dart';

import '../../core/widgets/glass.dart';

Future<bool> confirmJobAction(
  BuildContext context,
  String title,
  String detail,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class JobDataView extends StatelessWidget {
  const JobDataView({
    super.key,
    required this.loading,
    this.error,
    required this.retry,
    required this.child,
  });
  final bool loading;
  final String? error;
  final VoidCallback retry;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (loading) const LinearProgressIndicator(),
      if (error != null) ...[
        Text(error!),
        TextButton(
          onPressed: loading ? null : retry,
          child: const Text('Try again'),
        ),
      ],
      AbsorbPointer(absorbing: loading, child: child),
    ],
  );
}

String words(dynamic value) => '${value ?? ''}'.replaceAll('_', ' ');

Widget recordText(Map row, Iterable<String> fields) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final key in fields)
      if (row[key] != null)
        SelectableText(
          '${words(key)}: ${key.endsWith('_at') || key.endsWith('_deadline') ? displayDate(row[key]) : words(row[key])}',
        ),
  ],
);

Widget reportText(dynamic value) {
  if (value is Map) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in value.entries) ...[
          Text(
            words(entry.key),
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
  Widget build(BuildContext context) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in facts.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SelectableText(
              '${entry.key}: ${entry.value ?? 'Not provided'}',
            ),
          ),
      ],
    ),
  );
}

Widget statusChip(dynamic status) {
  const labels = {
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
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.info_outline, size: 16),
      const SizedBox(width: 4),
      GlassChip(label: labels[status] ?? 'Status unavailable'),
    ],
  );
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
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(message),
        ?action,
      ],
    ),
  );
}
