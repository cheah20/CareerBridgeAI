import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/confirm.dart';
import 'profile_header.dart';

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

DateTime? parseMonth(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value)) {
    return null;
  }
  return DateTime.tryParse('$value-01');
}

String monthLabel(Object? value) {
  if (value == 'present') return 'Present';
  final date = parseMonth(value);
  return date == null
      ? '${value ?? ''}'
      : '${months[date.month - 1]} ${date.year}';
}

Future<String?> pickMonth(
  BuildContext context,
  Object? value,
  String label, {
  required bool end,
}) {
  final now = DateTime.now();
  final initial = parseMonth(value) ?? now;
  var year = RegExp(r'^\d{4}$').hasMatch('$value')
      ? int.parse('$value')
      : initial.year;
  var month = initial.month;
  final firstYear = year < 1900 ? year : 1900;
  final lastYear = year > now.year + 10 ? year : now.year + 10;

  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: ModalTitle(label),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            DropdownButton<int>(
              value: month,
              items: [
                for (final (index, name) in months.indexed)
                  DropdownMenuItem(value: index + 1, child: Text(name)),
              ],
              onChanged: (value) => update(() => month = value!),
            ),
            DropdownButton<int>(
              value: year,
              menuMaxHeight: 320,
              items: [
                for (var option = lastYear; option >= firstYear; option--)
                  DropdownMenuItem(value: option, child: Text('$option')),
              ],
              onChanged: (value) => update(() => year = value!),
            ),
          ],
        ),
        actions: [
          if (end)
            TextButton(
              onPressed: () => Navigator.pop(context, 'present'),
              child: const Text('Present'),
            ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, year.toString().padLeft(4, '0')),
            child: const Text('Use year only'),
          ),
          if (value != null && value != '')
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Clear date'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}',
            ),
            child: const Text('Choose month'),
          ),
        ],
      ),
    ),
  );
}

Widget profileValue(String value, {String? label, bool multiline = false}) {
  final empty = value.trim().isEmpty;
  return Builder(
    builder: (context) => Text.rich(
      TextSpan(
        children: [
          if (label != null)
            TextSpan(text: multiline ? '$label\n' : '$label: '),
          TextSpan(
            text: empty ? 'Not added yet' : value,
            style: empty
                ? TextStyle(color: GlassTokens.of(context).textSub)
                : null,
          ),
        ],
      ),
    ),
  );
}

String display(dynamic value) {
  if (value == null) return '';
  if (value is List) {
    return value.map(display).join('; ');
  }
  if (value is Map) {
    return value.entries
        .where((entry) => entry.value != null && entry.value != '')
        .map(
          (entry) => switch (entry.key) {
            'start' || 'end' => monthLabel(entry.value),
            _ => display(entry.value),
          },
        )
        .join(', ');
  }
  return '$value';
}

class RecordsSection extends StatelessWidget {
  const RecordsSection({
    super.key,
    required this.title,
    required this.entry,
    required this.controller,
    required this.editing,
    required this.busy,
    required this.onEdit,
    required this.onRefresh,
  });

  final String title;
  final String entry;
  final TextEditingController controller;
  final bool editing;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final rows = (jsonDecode(controller.text) as List)
        .cast<Map<String, dynamic>>();
    final names = entry == 'education'
        ? {
            'level': 'Qualification',
            'field': 'Field of study',
            'institution': 'Institution',
            'end_year': 'Graduation year',
          }
        : {
            'title': 'Job title',
            'organisation': 'Organisation',
            'start': 'Start date',
            'end': 'End date',
            'type': 'Work type',
            'highlights': 'Highlights',
          };
    void save() => controller.text = jsonEncode(rows);
    return ProfileSection(
      title: title,
      editing: editing,
      busy: busy,
      onEdit: onEdit,
      children: [
        if (rows.isEmpty) Text('No $entry saved yet.'),
        for (final (index, row) in rows.indexed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (editing)
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            rows.removeAt(index);
                            save();
                            onRefresh();
                          },
                    child: const Text('Remove'),
                  ),
                ),
              _maybeTimeline(
                context,
                isTimeline: !editing && entry == 'experience',
                child: LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final name in names.entries)
                        SizedBox(
                          width: (constraints.maxWidth - 12) / 2,
                          child: switch ((editing, name.key)) {
                            (false, _) => profileValue(
                              switch (name.key) {
                                'start' || 'end' => monthLabel(row[name.key]),
                                'highlights' when row[name.key] is List =>
                                  (row[name.key] as List)
                                      .whereType<String>()
                                      .where((line) => line.trim().isNotEmpty)
                                      .join('\n'),
                                _ => display(row[name.key]),
                              },
                              label: name.value,
                              multiline: name.key == 'highlights',
                            ),
                            (true, 'start' || 'end') => OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                alignment: Alignment.centerLeft,
                              ),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final value = await pickMonth(
                                        context,
                                        row[name.key],
                                        name.value,
                                        end: name.key == 'end',
                                      );
                                      if (value == null || !context.mounted) {
                                        return;
                                      }
                                      row[name.key] = value;
                                      save();
                                      onRefresh();
                                    },
                              child: Text(
                                [
                                  name.value,
                                  monthLabel(row[name.key]),
                                ].where((value) => value.isNotEmpty).join(': '),
                              ),
                            ),
                            (true, _) => TextFormField(
                              key: ValueKey(
                                '$entry-$index-${name.key}-${row[name.key]}',
                              ),
                              enabled: !busy,
                              initialValue: row[name.key] is List
                                  ? (row[name.key] as List).join('\n')
                                  : '${row[name.key] ?? ''}',
                              decoration: InputDecoration(
                                labelText: name.key == 'highlights'
                                    ? '${name.value} (one per line)'
                                    : name.value,
                              ),
                              maxLines: name.key == 'highlights' ? 3 : 1,
                              onChanged: (value) {
                                row[name.key] = switch (name.key) {
                                  'end_year' => int.tryParse(value),
                                  'highlights' => value.split('\n'),
                                  _ => value,
                                };
                                save();
                              },
                            ),
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        if (editing)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              onPressed: busy
                  ? null
                  : () {
                      rows.add({});
                      save();
                      onRefresh();
                    },
              label: Text('Add $entry'),
            ),
          ),
      ],
    );
  }

  Widget _maybeTimeline(
    BuildContext context, {
    required bool isTimeline,
    required Widget child,
  }) {
    if (!isTimeline) return child;
    final t = GlassTokens.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: child),
      ],
    );
  }
}
