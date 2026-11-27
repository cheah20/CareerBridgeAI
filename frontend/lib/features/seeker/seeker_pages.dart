import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/widgets/redesign_parts.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../jobs/job_widgets.dart';
import 'seeker_api.dart';

class ResumeProfilePage extends ConsumerStatefulWidget {
  const ResumeProfilePage({super.key});

  @override
  ConsumerState<ResumeProfilePage> createState() => _ResumeProfileState();
}

class _ResumeProfileState extends ConsumerState<ResumeProfilePage> {
  static const labels = {
    'headline': 'Headline',
    'summary': 'Summary',
    'skills': 'Skills (comma separated)',
    'education': 'Education',
    'experience': 'Experience',
    'years_experience': 'Years of experience',
    'preferred_locations': 'Locations (comma separated)',
  };
  final fields = {for (final key in labels.keys) key: TextEditingController()};
  Map<String, dynamic>? diff;
  final selected = <String>{};
  bool busy = false;
  bool loaded = false;
  String? message;

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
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
        'skills' || 'preferred_locations' =>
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
            'highlights': 'Highlights (one per line)',
          };
    void save() => fields[key]!.text = jsonEncode(rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardHeader(title: labels[key]!),
        if (rows.isEmpty)
          Text(
            'No ${key == "education" ? "education" : "experience"} saved yet.',
          ),
        for (final (index, row) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      for (final name in names.entries)
                        SizedBox(
                          width: (constraints.maxWidth - 12) / 2,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TextFormField(
                              key: ValueKey(
                                '$key-$index-${name.key}-${row[name.key]}',
                              ),
                              initialValue: row[name.key] is List
                                  ? (row[name.key] as List).join('\n')
                                  : '${row[name.key] ?? ''}',
                              decoration: InputDecoration(
                                labelText: name.value,
                                fillColor: Theme.of(context)
                                    .inputDecorationTheme
                                    .fillColor,
                              ),
                              onChanged: (value) {
                                row[name.key] = name.key == 'end_year'
                                    ? int.tryParse(value)
                                    : name.key == 'highlights'
                                    ? value.split('\n')
                                    : value;
                                save();
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Remove entry',
                    visualDensity: VisualDensity.compact,
                    color: Theme.of(context).colorScheme.error,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            rows.removeAt(index);
                            save();
                          }),
                  ),
                ),
              ],
            ),
          ),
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
            label: Text(
              'Add ${key == 'education' ? 'education' : 'experience'}',
            ),
          ),
        ),
      ],
    );
  }

  String display(dynamic value) {
    if (value == null || value == '') return 'None';
    if (value is List) {
      return value.isEmpty ? 'None' : value.map(display).join('; ');
    }
    if (value is Map) {
      return value.values
          .where((v) => v != null && v != '')
          .map(display)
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
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(resumesProvider)),
          data: (rows) => GlassCard(
            child: Column(
              children: [
                const CardHeader(title: 'Saved resumes'),
                if (rows.isEmpty)
                  const JobEmptyState(
                    title: 'No saved resumes yet.',
                    message: 'Upload a resume to start your profile.',
                  ),
                for (final row in rows)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      title: Text(row['file_name'] as String),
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
                        onPressed: busy
                            ? null
                            : () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Delete this resume?'),
                                    content: const Text(
                                      'Its saved analyses will be removed. Resumes used by coach sessions or saved plans cannot be deleted.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('Keep'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true || !mounted) return;
                                await act(() async {
                                  await ref
                                      .read(seekerApiProvider)
                                      .request(
                                        '/resumes/${row['id']}',
                                        method: 'DELETE',
                                      );
                                  diff = null;
                                  selected.clear();
                                  ref.invalidate(resumesProvider);
                                  ref.invalidate(missionsProvider);
                                });
                              },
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
            return GlassCard(
              child: Column(
                children: [
                  for (final key in labels.keys)
                    if (key == 'education' || key == 'experience')
                      records(key)
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextField(
                          controller: fields[key],
                          decoration: InputDecoration(labelText: labels[key]),
                          maxLines: key == 'summary' ? 3 : 1,
                        ),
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
                  TextButton(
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
                          subtitle: Text(
                            'Saved: ${display(row['saved'])}\nRead from resume: ${display(row['extracted'])}',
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
              ),
            );
          },
        ),
      ],
    );
  }
}

class MissionPage extends ConsumerStatefulWidget {
  const MissionPage({super.key, this.interview = false});
  final bool interview;

  @override
  ConsumerState<MissionPage> createState() => _MissionPageState();
}

class _MissionPageState extends ConsumerState<MissionPage> {
  bool busy = false;
  String? message;

  Future<void> done(String path, Map<String, dynamic> body) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(seekerApiProvider)
          .request(path, method: 'POST', body: body);
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    }
    ref.invalidate(missionsProvider);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeader(
        kicker: 'Your confirmed plans',
        title: widget.interview ? 'Interview prep' : 'Learning roadmap',
        subtitle: widget.interview
            ? 'Practise questions and exercises from your confirmed plans.'
            : 'Track the learning steps you chose in your confirmed plans.',
        trailing: AvailableAction(
          label: 'Refresh',
          onPressed: busy ? null : () => ref.invalidate(missionsProvider),
        ),
      ),
      if (message != null) Text(message!),
      ref
          .watch(missionsProvider)
          .when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) =>
                RetryMessage('$e', () => ref.invalidate(missionsProvider)),
            data: (rows) => Column(
              children: [
                if (rows.isEmpty)
                  const JobEmptyState(
                    title: 'Confirm a plan with your coach to get started.',
                    message: 'Your confirmed plans appear here.',
                  ),
                for (final mission in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.card),
                    child: GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CardHeader(
                            title: mission['goal'] as String,
                            status: mission['status'] == 'active'
                                ? const StatusChip(label: 'Active')
                                : null,
                          ),
                          KeyFactsGrid(
                            facts: {'Target role': mission['target_role']},
                          ),
                          if (!widget.interview)
                            for (final step in mission['steps'] as List)
                              Material(
                                type: MaterialType.transparency,
                                child: ListTile(
                                  title: Text(step['task'] as String),
                                  subtitle: Text(
                                    step['due'] == null
                                        ? 'No date'
                                        : 'Due: ${displayDate(step['due'])}',
                                  ),
                                  trailing: step['status'] == 'done'
                                      ? const StatusChip(label: 'Done')
                                      : OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 32),
                                          ),
                                          onPressed:
                                              busy ||
                                                  mission['status'] != 'active'
                                              ? null
                                              : () => done(
                                                  '/missions/${mission['id']}/steps/${step['n']}/done',
                                                  {
                                                    'version':
                                                        mission['steps_version'],
                                                  },
                                                ),
                                          child: const Text('Mark done'),
                                        ),
                                ),
                              ),
                          if (widget.interview) ...[
                            if (mission['practice']['state'] != 'ready')
                              const Text(
                                'Your practice pack is being prepared. You can review your resume or continue your learning steps, then refresh here.',
                              ),
                            if (mission['practice']['state'] == 'ready') ...[
                              Text(
                                mission['practice']['receipt']?['model_used'] ==
                                        true
                                    ? 'AI-assisted preparation'
                                    : 'Prepared automatically',
                              ),
                              for (final skill
                                  in mission['practice']['skills'] as List)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      skill['skill'] as String,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    for (final question
                                        in skill['questions'] as List)
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Text('$question'),
                                      ),
                                    if (skill['exercise'] != null)
                                      Text('${skill['exercise']}'),
                                    TextButton(
                                      onPressed:
                                          busy ||
                                              skill['practised_at'] != null ||
                                              mission['status'] != 'active'
                                          ? null
                                          : () => done(
                                              '/agents/missions/${mission['id']}/practice/${Uri.encodeComponent(skill['skill'] as String)}/done',
                                              {},
                                            ),
                                      child: Text(
                                        skill['practised_at'] != null
                                            ? 'Practised'
                                            : 'Mark practised',
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
    ],
  );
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
