import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/undo.dart';
import '../auth/session.dart';
import 'language_picker.dart';
import 'profile_header.dart';
import 'profile_records.dart';
import 'profile_sections.dart';
import 'profile_sidebar.dart';
import 'seeker_api.dart';
import 'skill_picker.dart';

export 'mission_page.dart';
export 'profile_sidebar.dart' show RetryMessage;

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
    'language_levels': 'Language levels',
    'education': 'Education',
    'experience': 'Experience',
    'certifications': 'Certifications',
    'open_to_work': 'Open to work',
    'years_experience': 'Years of experience',
    'preferred_locations': 'Locations',
  };
  final fields = {
    for (final key in [
      'headline',
      'summary',
      'education',
      'experience',
      'certifications',
      'years_experience',
      'preferred_locations',
    ])
      key: TextEditingController(),
  };
  Map<String, dynamic>? diff;
  final selected = <String>{};
  String? editing;
  bool busy = false;
  bool loaded = false;
  bool leaving = false;
  String? message;
  final undo = UndoSlot();
  final hidden = <Object?>{};
  List<String> skills = [];
  List<Map<String, String>> languages = [];
  bool openToWork = false;
  String name = '';
  String location = '';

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
    fields['headline']!.text = '${data['headline'] ?? ''}';
    fields['summary']!.text = '${data['summary'] ?? ''}';
    fields['education']!.text = jsonEncode(data['education'] ?? []);
    fields['experience']!.text = jsonEncode(data['experience'] ?? []);
    final certs = data['certifications'] is List
        ? data['certifications'] as List
        : const [];
    fields['certifications']!.text = jsonEncode([
      for (final item in certs)
        if (item is Map)
          Map<String, dynamic>.from(item)
        else if ('$item'.trim().isNotEmpty)
          {'name': '$item'},
    ]);
    fields['years_experience']!.text = data['years_experience'] == null
        ? ''
        : '${data['years_experience']}';
    fields['preferred_locations']!.text =
        (data['preferred_locations'] as List? ?? const []).join(', ');
    skills = [
      for (final skill in data['skills'] as List? ?? const []) '$skill'.trim(),
    ]..removeWhere((skill) => skill.isEmpty);
    languages = _parseLanguages(data);
    openToWork = data['open_to_work'] == true;
    name = '${data['name'] ?? ''}';
    location = '${data['location'] ?? ''}';
  }

  List<Map<String, String>> _parseLanguages(Map<String, dynamic> data) {
    final rows = (data['language_levels'] as List? ?? const [])
        .whereType<Map>();
    final levels = {
      for (final row in rows)
        if ('${row['name'] ?? ''}'.trim().isNotEmpty)
          '${row['name']}'.trim().toLowerCase(): '${row['level'] ?? ''}'.trim(),
    };
    final out = <Map<String, String>>[];
    final seen = <String>{};
    for (final raw in data['languages'] as List? ?? const []) {
      final value = '$raw'.trim();
      if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
      out.add({'name': value, 'level': levels[value.toLowerCase()] ?? ''});
    }
    for (final row in rows) {
      final value = '${row['name'] ?? ''}'.trim();
      if (value.isNotEmpty && seen.add(value.toLowerCase())) {
        out.add({'name': value, 'level': '${row['level'] ?? ''}'.trim()});
      }
    }
    return out;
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
    'headline': fields['headline']!.text,
    'summary': fields['summary']!.text,
    'skills': skills,
    'languages': [for (final row in languages) row['name']!],
    'language_levels': [
      for (final row in languages)
        {
          'name': row['name'],
          'level': (row['level'] ?? '').isEmpty ? null : row['level'],
        },
    ],
    'education': jsonDecode(fields['education']!.text),
    'experience': jsonDecode(fields['experience']!.text),
    'certifications': certificationValues(fields['certifications']!.text),
    'open_to_work': openToWork,
    'years_experience': fields['years_experience']!.text.isEmpty
        ? null
        : double.parse(fields['years_experience']!.text),
    'preferred_locations': fields['preferred_locations']!.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(),
  };

  Future<void> save() async {
    final saved = await ref
        .read(seekerApiProvider)
        .request('/profile', method: 'PUT', body: values());
    fill(Map<String, dynamic>.from(saved as Map));
    diff = null;
    selected.clear();
    ref.invalidate(profileProvider);
    message = 'Profile saved.';
  }

  // leaving a section saves it, like Done on LinkedIn
  void toggle(String key) {
    final leaving = editing;
    setState(() => editing = editing == key ? null : key);
    if (leaving != null) act(save);
  }

  Widget records(String key) => RecordsSection(
    title: labels[key]!,
    entry: key == 'education' ? 'education' : 'experience',
    controller: fields[key]!,
    editing: editing == key,
    busy: busy,
    onEdit: () => toggle(key),
    onRefresh: () => setState(() {}),
  );

  Widget skillsSection(SkillCatalogue? catalogue) {
    final isEditing = editing == 'skills';
    return ProfileSection(
      title: labels['skills']!,
      editing: isEditing,
      busy: busy,
      onEdit: () => toggle('skills'),
      children: [
        if (isEditing)
          SkillPicker(
            skills: skills,
            busy: busy,
            onChanged: (next) => setState(() => skills = next),
          )
        else
          SkillChips(skills: skills, catalogue: catalogue),
      ],
    );
  }

  Widget languagesSection() {
    final isEditing = editing == 'languages';
    return ProfileSection(
      title: labels['languages']!,
      editing: isEditing,
      busy: busy,
      onEdit: () => toggle('languages'),
      children: [
        if (isEditing)
          LanguagePicker(
            languages: languages,
            busy: busy,
            onChanged: (next) => setState(() => languages = next),
          )
        else
          LanguageList(languages: languages),
      ],
    );
  }

  int completeness() {
    bool hasRows(String key) {
      try {
        final decoded = jsonDecode(fields[key]!.text);
        return decoded is List && decoded.isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    final checks = [
      fields['headline']!.text.trim().isNotEmpty,
      fields['summary']!.text.trim().isNotEmpty,
      skills.isNotEmpty,
      hasRows('experience'),
      hasRows('education'),
      languages.isNotEmpty,
      hasRows('certifications'),
      fields['years_experience']!.text.trim().isNotEmpty ||
          fields['preferred_locations']!.text.trim().isNotEmpty,
    ];
    return (checks.where((done) => done).length * 100 / checks.length).round();
  }

  void addSkills(Iterable<String> names) {
    final seen = {for (final skill in skills) skill.toLowerCase()};
    final next = [...skills];
    for (final raw in names) {
      final value = raw.trim();
      if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
      next.add(value);
    }
    if (next.length != skills.length) setState(() => skills = next);
  }

  Widget actions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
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
              onPressed: busy ? null : () => act(save),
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
              title: Text(labels[row['field']] ?? row['field'] as String),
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
                      .request('/profile', method: 'PUT', body: changes);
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

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final resumes = ref.watch(resumesProvider);
    final suggestions = ref.watch(suggestedSkillsProvider);
    final catalogue = ref.watch(skillCatalogueProvider).value;
    final session = ref.watch(sessionProvider);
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
        profile.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(profileProvider)),
          data: (data) {
            if (!loaded) {
              fill(data);
              loaded = true;
            }
            final displayName = name.trim().isNotEmpty
                ? name
                : (session.fullName ?? '');
            final main = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gaps.card,
              children: [
                ProfileHeaderCard(
                  name: displayName,
                  headline: fields['headline']!.text,
                  location: location,
                  openToWork: openToWork,
                  editing: editing == 'headline',
                  busy: busy,
                  onEdit: () => toggle('headline'),
                  editFields: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      ProfileField(
                        controller: fields['headline']!,
                        label: labels['headline']!,
                        enabled: !busy,
                        onChanged: (_) => setState(() {}),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Open to work'),
                        value: openToWork,
                        onChanged: busy
                            ? null
                            : (value) => setState(() => openToWork = value),
                      ),
                    ],
                  ),
                ),
                AboutSection(
                  summary: fields['summary']!,
                  editing: editing == 'about',
                  busy: busy,
                  onEdit: () => toggle('about'),
                  onChanged: (_) => setState(() {}),
                ),
                records('experience'),
                records('education'),
                skillsSection(catalogue),
                languagesSection(),
                CertificationsSection(
                  controller: fields['certifications']!,
                  editing: editing == 'certifications',
                  busy: busy,
                  onEdit: () => toggle('certifications'),
                  onRefresh: () => setState(() {}),
                ),
                PreferencesSection(
                  years: fields['years_experience']!,
                  locations: fields['preferred_locations']!,
                  editing: editing == 'work',
                  busy: busy,
                  onEdit: () => toggle('work'),
                  onRefresh: () => setState(() {}),
                ),
                actions(),
              ],
            );
            final side = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gaps.card,
              children: [
                ProfileCompletenessCard(percent: completeness()),
                SuggestionsCard(
                  suggestions: suggestions,
                  skills: skills,
                  catalogue: catalogue,
                  busy: busy,
                  onAdd: addSkills,
                  onRetry: () => ref.invalidate(suggestedSkillsProvider),
                ),
                SavedResumesCard(
                  resumes: resumes,
                  hidden: hidden,
                  busy: busy,
                  onDelete: deleteResume,
                  onRetry: () => ref.invalidate(resumesProvider),
                  onUpload: () => context.go('/seeker/analyse'),
                ),
              ],
            );
            if (ScreenSize.of(context).isCompact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  main,
                  const SizedBox(height: Gaps.section),
                  side,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: main),
                const SizedBox(width: Gaps.block),
                Expanded(child: side),
              ],
            );
          },
        ),
      ],
    );
  }
}
