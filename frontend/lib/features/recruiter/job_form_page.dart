import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/config.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../testing/testing_api.dart';
import 'recruiter_parts.dart';
import '../jobs/job_widgets.dart';
import '../jobs/jobs_api.dart';
import 'recruiter_sample.dart';

// Post a job, or edit one when jobId is set.
class JobFormPage extends StatefulWidget {
  const JobFormPage({
    super.key,
    this.jobId,
    this.store,
    this.checkDraft,
    this.jobsApi,
    this.companyId,
  });

  final JobsApi? jobsApi;
  final String? companyId;

  final int? jobId;
  final RecruiterSample? store;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)? checkDraft;

  @override
  State<JobFormPage> createState() => _JobFormPageState();
}

class _JobFormPageState extends State<JobFormPage> {
  RecruiterSample get _s => widget.store ?? recruiterSample;
  late Job? _job = widget.jobId == null ? null : _s.job(widget.jobId!);

  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: _job?.title);
  late final _description = TextEditingController(text: _job?.description);
  late final _skills = TextEditingController(text: _job?.skills.join(', '));
  late final _location = TextEditingController(text: _job?.location);
  late final _vacancies = TextEditingController(
    text: '${_job?.vacancies ?? 1}',
  );
  late String _experience = _job?.experience ?? experienceLevels.first;
  late String _education = _job?.education ?? educationLevels[1];
  late String _workMode = _job?.workMode ?? workModes.first;
  late String _workType = _job?.workType ?? workTypes.first;
  late DateTime? _closing = _job?.closing;

  bool _submitting = false;
  bool _checking = false;
  bool _saving = false;
  String? _savedId;
  int? _savedRevision;
  Map<String, dynamic>? _check;
  String? _checkError;
  bool _details = false;
  int _revision = 0;
  bool _extracting = false;
  List<String> _nice = [];

  // Suggestions only: the recruiter edits the skills field and saves as usual.
  Future<void> _extractSkills() async {
    final text = _description.text.trim();
    if (text.isEmpty || text.length > 20000) {
      showDone(
        context,
        text.isEmpty ? 'Write the job description first.' : 'The description is too long to scan. Shorten it to 20,000 characters.',
      );
      return;
    }
    setState(() => _extracting = true);
    try {
      final out = await widget.jobsApi!.call(
        '/recruiter/jobs/extract-skills',
        company: widget.companyId,
        method: 'POST',
        body: {'text': text},
      ) as Map;
      if (!mounted) return;
      final have = _skills.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final seen = have.map((s) => s.toLowerCase()).toSet();
      final added = [
        for (final s in (out['required'] as List).cast<String>())
          if (seen.add(s.toLowerCase())) s,
      ];
      setState(() {
        _skills.text = [...have, ...added].join(', ');
        _nice = (out['nice_to_have'] as List).cast<String>();
      });
      showDone(
        context,
        added.isEmpty && _nice.isEmpty
            ? 'No skills found in the description.'
            : 'Suggested skills added. Check them before you save.',
      );
    } catch (error) {
      if (mounted) showDone(context, errorText(error));
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  Future<void> _checkDraft() async {
    final revision = _revision;
    setState(() {
      _checking = true;
      _checkError = null;
      _check = null;
    });
    try {
      final result = widget.jobsApi != null
          ? await widget.jobsApi!.call(
              '/recruiter/jobs/$_savedId/check',
              company: widget.companyId,
              method: 'POST',
            ) as Map<String, dynamic>
          : await (widget.checkDraft ??
                HttpTestingApi(AppConfig.apiBaseUrl).checkJobDraft)({
              'title': _title.text,
              'description': _description.text,
              'required_skills': _skills.text
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList(),
              'location': _location.text,
              'closing_date': _closing?.toIso8601String().substring(0, 10),
              'experience': _experience,
              'education': _education,
              'work_mode': _workMode,
              'work_type': _workType,
              'vacancies': int.tryParse(_vacancies.text) ?? 1,
              'salary': '',
            });
      if (mounted && revision == _revision) setState(() => _check = result);
    } catch (_) {
      if (mounted) {
        setState(
          () => _checkError =
              'The draft check is unavailable. You can still save or submit.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Widget _draftFindings() {
    final findings = _check!['findings'] as List;
    final receipt = _check!['receipt'] as Map;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Prepared automatically · Job draft check',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          'Draft checked · ${displayDate(receipt['finished_at'])} · ${receipt['next_decision']}',
        ),
        TextButton(
          onPressed: () => setState(() => _details = !_details),
          child: Text(_details ? 'Hide details' : 'Why this appeared'),
        ),
        if (_details)
          const Text(
            'You requested a draft check. Rules checked the form and skill catalogue. No AI was used.',
          ),
        const Text(
          'These are draft findings for your company to review. They do not verify a job or remove it from view.',
        ),
        if (findings.isEmpty) const Text('No problems found'),
        for (final level in ['fix', 'look'])
          if (findings.any((f) => f['level'] == level)) ...[
            Text(
              level == 'fix' ? 'Please fix' : 'Worth a look',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final f in findings.where((f) => f['level'] == level))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  "${(f['field'] as String).replaceAll('_', ' ')}: ${f['text']} ${f['why']}",
                ),
              ),
          ],
      ],
    );
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _skills, _location, _vacancies]) {
      c.dispose();
    }
    super.dispose();
  }

  // Drafts need only a title; other fields are required before submitting.
  String? _required(String? v) => _submitting && (v ?? '').trim().isEmpty
      ? 'Fill this in before submitting.'
      : null;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final earliest = DateTime(now.year, now.month, now.day);
    final initial = _closing != null && !_closing!.isBefore(earliest)
        ? _closing!
        : now.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() {
        _closing = picked;
        _revision++;
        _check = null;
      });
    }
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _checking) return;
    setState(() => _submitting = submit);
    if (_title.text.trim().isEmpty) {
      _form.currentState!.validate();
      showDone(context, 'Enter a job title first.');
      return;
    }
    if (submit && (!_form.currentState!.validate() || _closing == null)) {
      showDone(
        context,
        _closing == null
            ? 'Choose a closing date before submitting.'
            : 'Fill in the fields marked in red.',
      );
      return;
    }
    final status = submit ? JobStatus.review : JobStatus.draft;
    final skills = _skills.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (widget.jobsApi != null) {
      await _saveConnected(submit, skills);
      return;
    }
    if (!submit) await _checkDraft();
    if (!mounted) return;
    final job =
        _job ??
        Job(
          id: 0,
          title: '',
          description: '',
          skills: const [],
          experience: '',
          education: '',
          workMode: '',
          workType: '',
          location: '',
          vacancies: 1,
          salary: '',
          closing: null,
          status: status,
        );
    job
      ..title = _title.text.trim()
      ..description = _description.text.trim()
      ..skills = skills
      ..experience = _experience
      ..education = _education
      ..workMode = _workMode
      ..workType = _workType
      ..location = _location.text.trim()
      ..vacancies = int.tryParse(_vacancies.text) ?? 1
      ..salary = ''
      ..closing = _closing
      ..status = status;
    if (_job == null) {
      _s.addJob(job);
      _job = job;
    } else {
      _s.changed();
    }
    showDone(
      context,
      submit
          ? '"${job.title}" was sent to the Admin for review.'
          : 'Draft saved.',
    );
    if (submit) context.go('/recruiter/jobs');
  }

  Future<void> _saveConnected(bool submit, List<String> skills) async {
    final api = widget.jobsApi!;
    final company = widget.companyId!;
    final revision = _revision;
    setState(() => _saving = true);
    try {
      final saved = await api.call(
        _savedId == null ? '/recruiter/jobs' : '/recruiter/jobs/$_savedId',
        company: company,
        method: _savedId == null ? 'POST' : 'PUT',
        body: {
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'required_skills': skills,
          'location': _location.text.trim(),
          'application_deadline': _closing?.toIso8601String().substring(0, 10),
          'experience_level': _experience,
          'education_requirement': _education,
          'work_mode': _workMode,
          'work_type': _workType,
          'vacancy_count': int.tryParse(_vacancies.text) ?? 1,
        },
      ) as Map;
      if (!mounted) return;
      _savedId = saved['id'] as String;
      _savedRevision = revision;
      if (submit) {
        await api.call(
          '/recruiter/jobs/$_savedId/submit',
          company: company,
          method: 'POST',
        );
        if (!mounted) return;
        showDone(context, 'The job was sent for review.');
        context.go('/recruiter/jobs');
      } else {
        showDone(context, 'Draft saved.');
        if (_revision == revision) await _checkDraft();
      }
    } catch (error) {
      if (mounted) showDone(context, errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dropdown(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> onChanged,
  ) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: options.contains(value) ? value : options.first,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final o in options)
        DropdownMenuItem(value: o, child: Text(jobLabels[o] ?? o)),
    ],
    onChanged: (v) => setState(() => onChanged(v!)),
  );

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    if (widget.jobId != null && _job == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BackLink(
            label: 'Back to job postings',
            path: '/recruiter/jobs',
          ),
          const SizedBox(height: 12),
          const PageHeader(
            kicker: 'Recruiter',
            title: 'Job not found',
            subtitle: 'It may have been deleted. Go back to your job postings.',
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const BackLink(label: 'Back to job postings', path: '/recruiter/jobs'),
        const SizedBox(height: 8),
        PageHeader(
          kicker: _job == null ? '' : 'Recruiter',
          title: _job == null ? 'Post a job' : 'Edit job',
          subtitle:
              'Describe the work and the skills applicants need for the role.',
          trailing: widget.jobsApi == null
              ? const StatusChip(label: 'Sample data')
              : null,
        ),
        GlassCard(
          child: Form(
            key: _form,
            onChanged: () {
              _revision++;
              if (_check != null) setState(() => _check = null);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('job-title'),
                  controller: _title,
                  decoration: const InputDecoration(
                    labelText: 'Job title *',
                    hintText: 'For example: Junior Data Analyst',
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Enter a job title.' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('job-description'),
                  controller: _description,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Job description *',
                    hintText: 'Main duties and what a normal week looks like',
                  ),
                  validator: _required,
                ),
                if (widget.jobsApi != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: _extracting || _saving ? null : _extractSkills,
                      child: Text(
                        _extracting ? 'Extracting skills...' : 'Extract skills',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('job-skills'),
                  controller: _skills,
                  decoration: const InputDecoration(
                    labelText: 'Required skills *',
                    hintText: 'Separate with commas, for example: SQL, Excel, Power BI',
                  ),
                  validator: _required,
                ),
                if (_nice.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Nice to have, not saved with the job: ${_nice.join(', ')}',
                    ),
                  ),
                const SizedBox(height: 16),
                FieldPair(
                  _dropdown(
                    'Experience level *',
                    _experience,
                    experienceLevels,
                    (v) => _experience = v,
                  ),
                  _dropdown(
                    'Education requirement *',
                    _education,
                    educationLevels,
                    (v) => _education = v,
                  ),
                ),
                const SizedBox(height: 16),
                FieldPair(
                  _dropdown(
                    'Work mode *',
                    _workMode,
                    workModes,
                    (v) => _workMode = v,
                  ),
                  _dropdown(
                    'Work type *',
                    _workType,
                    workTypes,
                    (v) => _workType = v,
                  ),
                ),
                const SizedBox(height: 16),
                FieldPair(
                  TextFormField(
                    key: const Key('job-location'),
                    controller: _location,
                    decoration: const InputDecoration(
                      labelText: 'Location *',
                      hintText: 'For example: Melaka',
                    ),
                    validator: _required,
                  ),
                  TextFormField(
                    controller: _vacancies,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Number of openings',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FieldPair(
                  const SizedBox.shrink(),
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(8),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Closing date *',
                        helperText: 'Choose when applications close.',
                        suffixIcon: const Icon(Icons.event_outlined),
                        errorText: _submitting && _closing == null
                            ? 'Choose a date before submitting.'
                            : null,
                      ),
                      child: Text(
                        _closing == null
                            ? 'Choose a date'
                            : shortDate(_closing!),
                        style: TextStyle(fontSize: 16, color: t.text),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.row,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: t.textSub),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Submitting sends the job to the Admin for review. Job seekers see it once it is approved.',
                          style: TextStyle(fontSize: 15, color: t.textSub),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed:
                      _checking ||
                          _saving ||
                          (widget.jobsApi != null &&
                              _savedRevision != _revision)
                      ? null
                      : _checkDraft,
                  child: Text(
                    _checking ? 'Checking draft...' : 'Check this draft',
                  ),
                ),
                if (_checkError != null) Text(_checkError!),
                if (_check != null) _draftFindings(),
                const SizedBox(height: 12),
                if ((_check?['findings'] as List? ?? []).any(
                  (f) => f['level'] == 'fix',
                ))
                  const Text(
                    'Some points need attention. You decide whether to change them before submitting.',
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(132, 44),
                      ),
                      onPressed: _checking || _saving
                          ? null
                          : () => _save(submit: false),
                      child: const Text('Save as draft'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(132, 44),
                      ),
                      onPressed: _checking || _saving
                          ? null
                          : () => _save(submit: true),
                      child: const Text('Submit for review'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
