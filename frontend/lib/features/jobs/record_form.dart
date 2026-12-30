import 'package:flutter/material.dart';

import '../../core/widgets/calendar.dart';
import '../../core/widgets/page_parts.dart';
import 'job_widgets.dart';

Future<Map<String, dynamic>?> editRecord(
  BuildContext context,
  String title,
  Map<String, dynamic> initial, {
  Map<String, List<String>> choices = const {},
  Map<String, String> labels = const {},
  Set<String> requiredFields = const {},
  Set<String> numbers = const {},
  Set<String> lists = const {},
  Set<String> dateTimes = const {},
  VoidCallback? preview,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _RecordEditor(
    title: title,
    initial: initial,
    choices: choices,
    labels: labels,
    requiredFields: requiredFields,
    numbers: numbers,
    lists: lists,
    dateTimes: dateTimes,
    preview: preview,
  ),
);

// Reads "14:30", "9", "2:30 pm" or "11am" as a time of day.
TimeOfDay? parseTime(String text) {
  final m = RegExp(
    r'^(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (m == null) return null;
  var hour = int.parse(m[1]!);
  final minute = int.parse(m[2] ?? '0');
  final half = m[3]?.toLowerCase();
  if (minute > 59) return null;
  if (half != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (half == 'pm' ? 12 : 0);
  } else if (hour > 23) {
    return null;
  }
  return TimeOfDay(hour: hour, minute: minute);
}

// The backend wants a full timestamp with the local timezone, e.g. +08:00.
String localStamp(DateTime day, TimeOfDay time) {
  final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  final offset = at.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final h = offset.inHours.abs().toString().padLeft(2, '0');
  final m = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
  return '${at.toIso8601String().substring(0, 19)}$sign$h:$m';
}

class _RecordEditor extends StatefulWidget {
  const _RecordEditor({
    required this.title,
    required this.initial,
    required this.choices,
    required this.labels,
    required this.requiredFields,
    required this.numbers,
    required this.lists,
    required this.dateTimes,
    this.preview,
  });
  final String title;
  final Map<String, dynamic> initial;
  final Map<String, List<String>> choices;
  final Map<String, String> labels;
  final Set<String> requiredFields;
  final Set<String> numbers;
  final Set<String> lists;
  final Set<String> dateTimes;
  final VoidCallback? preview;
  @override
  State<_RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<_RecordEditor> {
  final form = GlobalKey<FormState>();
  late final fields = {
    for (final entry in widget.initial.entries)
      entry.key: TextEditingController(
        text: entry.value is List
            ? (entry.value as List).join(', ')
            : '${entry.value ?? ''}',
      ),
  };
  late final days = <String, DateTime?>{
    for (final key in widget.dateTimes)
      key: DateTime.tryParse('${widget.initial[key] ?? ''}')?.toLocal(),
  };
  late final dayText = {
    for (final key in widget.dateTimes)
      key: TextEditingController(
        text: days[key] == null ? '' : displayDay(days[key]!),
      ),
  };
  late final times = {
    for (final key in widget.dateTimes)
      key: TextEditingController(
        text: days[key] == null
            ? ''
            : '${days[key]!.hour.toString().padLeft(2, '0')}:${days[key]!.minute.toString().padLeft(2, '0')}',
      ),
  };

  static String displayDay(DateTime d) {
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
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  Future<void> pickDay(String key) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = days[key];
    final picked = await pickCalendarDay(
      context,
      initial: current != null && !current.isBefore(today) ? current : null,
      first: today,
      last: today.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      days[key] = picked;
      dayText[key]!.text = displayDay(picked);
    });
  }

  Widget dateTimeField(String key) {
    final label = widget.labels[key] ?? words(key);
    final needed = widget.requiredFields.contains(key);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            key: Key('$key-day'),
            controller: dayText[key],
            readOnly: true,
            onTap: () => pickDay(key),
            decoration: InputDecoration(
              labelText: label,
              hintText: 'Choose a date',
              suffixIcon: const Icon(Icons.calendar_today_outlined),
            ),
            validator: (_) =>
                needed && days[key] == null ? 'Choose a date.' : null,
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 190,
          child: TextFormField(
            key: Key('$key-time'),
            controller: times[key],
            decoration: const InputDecoration(
              labelText: 'Time',
              hintText: '14:30 or 2:30 pm',
            ),
            validator: (v) {
              final text = (v ?? '').trim();
              if (text.isEmpty) {
                return needed || days[key] != null ? 'Enter a time.' : null;
              }
              return parseTime(text) == null
                  ? 'Use a time such as 14:30.'
                  : null;
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PageHeader(
      kicker: 'Details',
      title: widget.title,
      subtitle: 'Review your changes before saving.',
    ),
    content: SizedBox(
      width: 650,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final key in fields.keys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: widget.dateTimes.contains(key)
                      ? dateTimeField(key)
                      : widget.choices.containsKey(key)
                      ? DropdownButtonFormField<String>(
                          initialValue:
                              widget.choices[key]!.contains(fields[key]!.text)
                              ? fields[key]!.text
                              : widget.choices[key]!.first,
                          decoration: InputDecoration(
                            labelText: widget.labels[key] ?? words(key),
                          ),
                          items: [
                            for (final v in widget.choices[key]!)
                              DropdownMenuItem(
                                value: v,
                                child: Text(fieldLabel(v)),
                              ),
                          ],
                          onChanged: (v) => fields[key]!.text = v!,
                        )
                      : TextFormField(
                          controller: fields[key],
                          maxLines:
                              [
                                'description',
                                'interview_note',
                                'content',
                              ].contains(key)
                              ? 4
                              : 1,
                          decoration: InputDecoration(
                            labelText: widget.labels[key] ?? words(key),
                          ),
                          validator: (v) {
                            final text = (v ?? '').trim();
                            if (widget.requiredFields.contains(key) &&
                                text.isEmpty) {
                              return 'Please complete this field.';
                            }
                            if (widget.numbers.contains(key) &&
                                ((int.tryParse(text) ?? 0) < 1 ||
                                    (int.tryParse(text) ?? 0) > 10000)) {
                              return 'Enter a whole number from 1 to 10000.';
                            }
                            if (key == 'salary_min' || key == 'salary_max') {
                              if (text.isNotEmpty &&
                                  !RegExp(r'^\d{1,10}(\.\d{1,2})?$')
                                      .hasMatch(text)) {
                                return 'Enter a monthly salary with up to two decimal places.';
                              }
                              final from = double.tryParse(
                                fields['salary_min']?.text.trim() ?? '',
                              );
                              final to = double.tryParse(
                                fields['salary_max']?.text.trim() ?? '',
                              );
                              if (key == 'salary_max' &&
                                  from != null &&
                                  to != null &&
                                  from > to) {
                                return 'Enter an amount at least as large as the starting salary.';
                              }
                            }
                            if (key == 'application_deadline' &&
                                text.isNotEmpty &&
                                (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
                                        .hasMatch(text) ||
                                    (DateTime.tryParse(text) == null ||
                                        DateTime.parse(text)
                                                .toIso8601String()
                                                .substring(0, 10) !=
                                            text))) {
                              return 'Use a date such as 2026-12-15.';
                            }
                            return null;
                          },
                        ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (widget.preview != null)
        TextButton(
          onPressed: widget.preview,
          child: const Text('Preview talent pool'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(context, {
            for (final entry in fields.entries)
              entry.key: widget.dateTimes.contains(entry.key)
                  ? (days[entry.key] == null
                        ? null
                        : localStamp(
                            days[entry.key]!,
                            parseTime(times[entry.key]!.text)!,
                          ))
                  : widget.lists.contains(entry.key)
                  ? entry.value.text
                        .split(',')
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toList()
                  : widget.numbers.contains(entry.key)
                  ? int.parse(entry.value.text.trim())
                  : entry.value.text.trim().isEmpty &&
                        !widget.requiredFields.contains(entry.key)
                  ? null
                  : entry.value.text.trim(),
          });
        },
        child: const Text('Save changes'),
      ),
    ],
  );
  @override
  void dispose() {
    for (final controller in [
      ...fields.values,
      ...dayText.values,
      ...times.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }
}
