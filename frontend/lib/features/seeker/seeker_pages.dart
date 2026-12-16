import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/fathiyah_palette.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/confirm.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/first_run.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/undo.dart';
import '../jobs/job_widgets.dart';
import 'fathiyah_parts.dart';
import 'seeker_api.dart';

export 'mission_page.dart';

class ResumeProfilePage extends ConsumerStatefulWidget {
  const ResumeProfilePage({super.key});

  @override
  ConsumerState<ResumeProfilePage> createState() => _ResumeProfileState();
}

class _ResumeProfileState extends ConsumerState<ResumeProfilePage> {
  static const labels = {
    'headline': 'Headline',
    'summary': 'Summary',
    'skills': 'Skills',
    'languages': 'Languages',
    'education': 'Education',
    'experience': 'Experience',
    'years_experience': 'Years of experience',
    'preferred_locations': 'Locations',
  };
  final fields = {for (final key in labels.keys) key: TextEditingController()};
  Map<String, dynamic>? diff;
  final selected = <String>{};
  final editing = <String>{};
  bool busy = false;
  bool loaded = false;
  bool leaving = false;
  String? message;
  final undo = UndoSlot();
  final hidden = <Object?>{};

  @override
  void dispose() {
    leaving = true;
    undo.flush();
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // the call goes out when the undo countdown ends, or when the page is left
  void deleteResume(Map row) {
    final id = row['id'];
    final api = ref.read(seekerApiProvider);
    final box = ProviderScope.containerOf(context, listen: false);
    void refresh() {
      box.invalidate(resumesProvider);
      box.invalidate(missionsProvider);
      box.invalidate(latestAnalysesProvider);
    }

    setState(() => hidden.add(id));
    undo.start(
      context,
      label: '${row['file_name']} deleted',
      back: '${row['file_name']} restored',
      undo: () => setState(() => hidden.remove(id)),
      commit: () async {
        if (leaving) {
          try {
            await api.request('/resumes/$id', method: 'DELETE');
            refresh();
          } catch (_) {
            // the page is gone; the resume shows again on next load
          }
          return;
        }
        await act(() async {
          await api.request('/resumes/$id', method: 'DELETE');
          diff = null;
          selected.clear();
          refresh();
        });
        if (!mounted) return;
        if (message != null) setState(() => hidden.remove(id));
        // the page message sits above the fold, so say it here too
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message ?? 'Resume deleted.')));
      },
    );
  }

  void fill(Map<String, dynamic> data) {
    for (final key in fields.keys) {
      final value = data[key];
      fields[key]!.text = key == 'education' || key == 'experience'
          ? jsonEncode(value ?? [])
          : value is List
          ? value.join(', ')
          : '${value ?? ''}';
    }
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    }
    if (mounted) setState(() => busy = false);
  }

  Map<String, dynamic> values() => {
    for (final key in fields.keys)
      key: switch (key) {
        'education' || 'experience' => jsonDecode(fields[key]!.text),
        'skills' || 'languages' || 'preferred_locations' =>
          fields[key]!.text
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(),
        'years_experience' =>
          fields[key]!.text.isEmpty ? null : double.parse(fields[key]!.text),
        _ => fields[key]!.text,
      },
  };

  static const months = [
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
    if (value is! String ||
        !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value)) {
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

  Future<String?> pickMonth(Object? value, String label, {required bool end}) {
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

  Widget field(String key) => TextField(
    enabled: !busy,
    controller: fields[key],
    decoration: InputDecoration(
      labelText: switch (key) {
        'skills' ||
        'languages' ||
        'preferred_locations' => '${labels[key]} (comma separated)',
        _ => labels[key],
      },
    ),
    maxLines: key == 'summary' ? 3 : 1,
  );

  Widget section(String title, List<Widget> children, {String? editKey}) =>
      GlassCard(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (editKey == null)
              CardHeader(title: title)
            else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.sectionHeading,
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            if (!editing.remove(editKey)) editing.add(editKey);
                          }),
                    child: Text(
                      editing.contains(editKey)
                          ? 'Done editing'
                          : 'Edit ${title.toLowerCase()}',
                    ),
                  ),
                ],
              ),
            ...children,
          ],
        ),
      );

  Widget records(String key) {
    final rows = (jsonDecode(fields[key]!.text) as List)
        .cast<Map<String, dynamic>>();
    final names = key == 'education'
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
    void save() => fields[key]!.text = jsonEncode(rows);
    final isEditing = editing.contains(key);
    final entry = key == 'education' ? 'education' : 'experience';
    return section(labels[key]!, [
      if (rows.isEmpty) Text('No $entry saved yet.'),
      for (final (index, row) in rows.indexed)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (isEditing)
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          rows.removeAt(index);
                          save();
                        }),
                  child: const Text('Remove'),
                ),
              ),
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final name in names.entries)
                    SizedBox(
                      width: (constraints.maxWidth - 12) / 2,
                      child: switch ((isEditing, name.key)) {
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
                                    row[name.key],
                                    name.value,
                                    end: name.key == 'end',
                                  );
                                  if (value == null || !mounted) return;
                                  setState(() {
                                    row[name.key] = value;
                                    save();
                                  });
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
                            '$key-$index-${name.key}-${row[name.key]}',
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
          ],
        ),
      if (isEditing)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 18),
            onPressed: busy
                ? null
                : () => setState(() {
                    rows.add({});
                    save();
                  }),
            label: Text('Add $entry'),
          ),
        ),
    ], editKey: key);
  }

  Widget profileValue(String value, {String? label, bool multiline = false}) {
    final empty = value.trim().isEmpty;
    return Text.rich(
      TextSpan(
        children: [
          if (label != null)
            TextSpan(text: multiline ? '$label\n' : '$label: '),
          TextSpan(
            text: empty ? 'Not added yet' : value,
            style: empty ? const TextStyle(color: FathiyahPalette.muted) : null,
          ),
        ],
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

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final resumes = ref.watch(resumesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: 'Your saved information',
          title: 'Resume profile',
          subtitle:
              'Review extracted details and choose which changes to save.',
          trailing: OutlinedButton(
            onPressed: () => context.go('/seeker/analyse'),
            child: const Text('Upload and analyse a resume'),
          ),
        ),
        if (message != null) Text(message!),
        resumes.when(
          // same card and rows as the saved list below
          loading: () => GlassCard(
            child: Column(
              children: [
                const CardHeader(title: 'Saved resumes'),
                Skeleton(
                  Column(
                    children: [
                      for (final name in [.6, .45])
                        ListTile(
                          title: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: name,
                            child: const Bone(height: 14),
                          ),
                          subtitle: const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: .3,
                              child: Bone(height: 11),
                            ),
                          ),
                          trailing: const Bone(
                            width: 24,
                            height: 24,
                            radius: 6,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(resumesProvider)),
          data: (rows) => GlassCard(
            child: Column(
              children: [
                const CardHeader(title: 'Saved resumes'),
                if (rows.isNotEmpty)
                  const FathiyahMuted(
                    'Deleting a resume also removes its saved analyses. Coach sessions and saved plans stay.',
                  ),
                if (rows.every((row) => hidden.contains(row['id'])))
                  FirstRun(
                    title: 'No saved resumes yet.',
                    message: 'Upload a resume to start your profile.',
                    label: 'Upload resume',
                    onPressed: () => context.go('/seeker/analyse'),
                    card: false,
                  ),
                for (final row in rows)
                  UndoRow(
                    gone: hidden.contains(row['id']),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        title: Text(
                          row['file_name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (row['created_at'] != null)
                              'Uploaded ${displayDate(row['created_at']).split(',').first}',
                            if (row['file_removed'] == true)
                              'Photo removed after analysis',
                          ].join(' · '),
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete resume',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: busy ? null : () => deleteResume(row),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Gaps.card),
        profile.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(profileProvider)),
          data: (data) {
            if (!loaded) {
              fill(data);
              loaded = true;
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gaps.card,
              children: [
                section('Profile details', [
                  field('headline'),
                  field('summary'),
                ]),
                section('Skills', [
                  if (editing.contains('skills'))
                    field('skills')
                  else
                    profileValue(fields['skills']!.text),
                ], editKey: 'skills'),
                records('education'),
                records('experience'),
                section('Languages', [
                  if (editing.contains('languages'))
                    field('languages')
                  else
                    profileValue(fields['languages']!.text),
                ], editKey: 'languages'),
                section('Work preferences', [
                  field('years_experience'),
                  field('preferred_locations'),
                ]),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                diff = Map<String, dynamic>.from(
                                  await ref
                                          .read(seekerApiProvider)
                                          .request('/profile/diff')
                                      as Map,
                                );
                                selected.clear();
                              }),
                        child: const Text('Compare latest analysis'),
                      ),
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                final saved = await ref
                                    .read(seekerApiProvider)
                                    .request(
                                      '/profile',
                                      method: 'PUT',
                                      body: values(),
                                    );
                                fill(Map<String, dynamic>.from(saved as Map));
                                diff = null;
                                selected.clear();
                                ref.invalidate(profileProvider);
                                message = 'Profile saved.';
                              }),
                        child: const Text('Save profile'),
                      ),
                    ],
                  ),
                ),
                if (diff != null) ...[
                  if ((diff!['fields'] as List).isEmpty)
                    const Text('No extracted changes to review.'),
                  for (final row in diff!['fields'] as List)
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        value: selected.contains(row['field']),
                        title: Text(
                          labels[row['field']] ?? row['field'] as String,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            profileValue(display(row['saved']), label: 'Saved'),
                            profileValue(
                              display(row['extracted']),
                              label: 'Read from resume',
                            ),
                          ],
                        ),
                        onChanged: busy
                            ? null
                            : (value) => setState(() {
                                if (value == true) {
                                  selected.add(row['field'] as String);
                                } else {
                                  selected.remove(row['field']);
                                }
                              }),
                      ),
                    ),
                  FilledButton(
                    onPressed: busy || selected.isEmpty
                        ? null
                        : () => act(() async {
                            final changes = {
                              for (final row in diff!['fields'] as List)
                                if (selected.contains(row['field']))
                                  row['field'] as String: row['extracted'],
                            };
                            final saved = await ref
                                .read(seekerApiProvider)
                                .request(
                                  '/profile',
                                  method: 'PUT',
                                  body: changes,
                                );
                            fill(Map<String, dynamic>.from(saved as Map));
                            diff = null;
                            selected.clear();
                            ref.invalidate(profileProvider);
                            message = 'Selected changes saved.';
                          }),
                    child: const Text('Confirm selected changes'),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class RetryMessage extends StatelessWidget {
  const RetryMessage(this.message, this.retry, {super.key});
  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(message),
      TextButton(onPressed: retry, child: const Text('Try again')),
    ],
  );
}
