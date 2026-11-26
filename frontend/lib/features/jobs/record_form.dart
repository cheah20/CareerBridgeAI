import 'package:flutter/material.dart';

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
    preview: preview,
  ),
);

class _RecordEditor extends StatefulWidget {
  const _RecordEditor({
    required this.title,
    required this.initial,
    required this.choices,
    required this.labels,
    required this.requiredFields,
    required this.numbers,
    required this.lists,
    this.preview,
  });
  final String title;
  final Map<String, dynamic> initial;
  final Map<String, List<String>> choices;
  final Map<String, String> labels;
  final Set<String> requiredFields;
  final Set<String> numbers;
  final Set<String> lists;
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
                  child: widget.choices.containsKey(key)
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
                                child: Text(jobLabels[v] ?? words(v)),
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
                            if (key == 'interview_at' &&
                                (DateTime.tryParse(text) == null ||
                                    !RegExp(r'(Z|[+-]\d{2}:\d{2})$')
                                        .hasMatch(text))) {
                              return 'Enter a date and time with timezone.';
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
              entry.key: widget.lists.contains(entry.key)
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
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }
}
