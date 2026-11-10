import 'package:flutter/material.dart';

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
      if (row[key] != null) SelectableText('${words(key)}: ${words(row[key])}'),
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
