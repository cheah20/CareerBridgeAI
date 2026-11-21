import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/redesign_parts.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../auth/session.dart';
import '../shell/server_status.dart';
import '../../core/widgets/page_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';
import 'record_form.dart';
import 'resume_viewer.dart';

class RecruiterWorkspace extends ConsumerStatefulWidget {
  const RecruiterWorkspace({
    super.key,
    required this.page,
    this.id,
    this.jobId,
    this.reportId,
    required this.preview,
  });
  final String page;
  final String? id;
  final String? jobId;
  final String? reportId;
  final Widget preview;
  @override
  ConsumerState<RecruiterWorkspace> createState() => _RecruiterState();
}

class _RecruiterState extends ConsumerState<RecruiterWorkspace> {
  List memberships = [];
  bool membershipsLoaded = false;
  Map? company;
  List jobs = [];
  List applicants = [];
  List arrivals = [];
  Map? selectedApplicant;
  Map? detail;
  List history = [];
  Map? report;
  List requests = [];
  Map? check;
  Map? autoReports;
  String? selectedJob;
  String? status;
  String? error;
  String? notice;
  bool busy = false;
  int offset = 0;
  int jobOffset = 0;

  String? get companyId => ref.read(companySelectionProvider);
  JobsApi get api => ref.read(jobsApiProvider);
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) => api.call(
    '/recruiter$path',
    company: companyId,
    method: method,
    body: body,
  );

  @override
  void initState() {
    super.initState();
    selectedJob = widget.jobId;
    status = widget.page == 'interviews' ? 'interview' : null;
    Future.microtask(() {
      if (!ref.read(sessionProvider).isPreview) discoverCompanies();
    });
  }

  @override
  void didUpdateWidget(covariant RecruiterWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page ||
        oldWidget.id != widget.id ||
        oldWidget.jobId != widget.jobId) {
      detail = null;
      report = null;
      check = null;
      requests = [];
      offset = 0;
      selectedJob = widget.jobId;
      status = widget.page == 'interviews' ? 'interview' : null;
      if (companyId != null && !ref.read(sessionProvider).isPreview) load();
    }
  }

  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    final session = ref.read(sessionProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted && ref.read(sessionProvider) == session) {
        setState(() {
          error = 'The service could not complete this action. Check your access and try again.';
          company = null;
          jobs = [];
          applicants = [];
          detail = null;
          report = null;
          check = null;
          requests = [];
        });
      }
    }
    if (mounted && ref.read(sessionProvider) == session) {
      setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    final session = ref.read(sessionProvider);
    final selectedCompany = companyId;
    bool current() =>
        mounted &&
        ref.read(sessionProvider) == session &&
        companyId == selectedCompany;
    final profile = await call('/company') as Map;
    if (widget.page == 'company') {
      final reports = await call('/company/auto-reports') as Map;
      if (current()) {
        setState(() {
          company = profile;
          autoReports = reports;
        });
      }
      return;
    }
    if (widget.id != null && ['detail', 'manage'].contains(widget.page)) {
      final data = await call('/applications/${widget.id}') as Map;
      final changes = await api.all(
        '/recruiter/applications/${widget.id}/history',
        company: companyId,
      );
      final questions = await api.all(
        '/recruiter/applications/${widget.id}/requests',
        company: companyId,
      );
      final restored = widget.reportId == null
          ? null
          : await call('/applications/${widget.id}/report/${widget.reportId}')
                as Map;
      if (current()) {
        setState(() {
          company = profile;
          detail = data;
          history = changes;
          requests = questions;
          if (restored != null) report = restored;
        });
      }
      return;
    }
    final rows = widget.page == 'edit'
        ? [await call('/jobs/${widget.id}')]
        : await call('/jobs?offset=$jobOffset') as List;
    if (['applicants', 'interviews'].contains(widget.page) &&
        selectedJob != null &&
        !rows.any((j) => j['id'] == selectedJob)) {
      rows.add(await call('/jobs/$selectedJob'));
    }
    List people = [];
    selectedJob ??= rows.isEmpty ? null : '${rows.first['id']}';
    if (['applicants', 'interviews'].contains(widget.page) &&
        selectedJob != null) {
      final all = await api.all(
        '/recruiter/jobs/$selectedJob/applicants',
        company: companyId,
      );
      arrivals = all;
      final page = all
          .where((a) => status == null || a['status'] == status)
          .skip(offset)
          .take(6)
          .toList();
      people = await Future.wait(
        page.map((a) async {
          final evidence = await call('/applications/${a['id']}') as Map;
          return {
            ...a as Map,
            'skills': evidence['skills'],
            'interview': evidence['application'],
          };
        }),
      );
    }
    if (current()) {
      setState(() {
        company = profile;
        jobs = rows;
        applicants = people;
        selectedApplicant = people.isEmpty ? null : people.first as Map;
      });
    }
  }

  Future<void> load() => act(refresh);

  Future<void> discoverCompanies() => act(() async {
    final session = ref.read(sessionProvider);
    final rows = await api.call('/recruiter/companies') as List;
    if (!mounted || ref.read(sessionProvider) != session) return;
    setState(() {
      memberships = rows;
      membershipsLoaded = true;
    });
    final selected = companyId;
    if (!rows.any((row) => row['id'] == selected)) {
      ref
          .read(companySelectionProvider.notifier)
          .select(rows.length == 1 ? '${rows.first['id']}' : null);
    }
    if (companyId != null) await refresh();
  });

  Future<void> chooseCompany(String id) => act(() async {
    ref.read(companySelectionProvider.notifier).select(id);
    setState(() {
      company = null;
      jobs = [];
      applicants = [];
      detail = null;
      selectedJob = null;
      report = null;
      check = null;
      requests = [];
      offset = 0;
      jobOffset = 0;
    });
    await refresh();
  });

  Future<void> uploadProof() async {
    final selected = companyId;
    if (selected == null) return;
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    if (file == null || !mounted || companyId != selected) {
      return;
    }
    await act(() async {
      final bytes = await file.xFile.readAsBytes();
      if (!mounted || companyId != selected) return;
      await api.api.uploadProof(
        selected,
        bytes,
        file.name.split('.').last.toLowerCase(),
      );
      if (mounted) setState(() => notice = 'Proof uploaded for Admin review.');
      await refresh();
    });
  }

  Future<void> editCompany() async {
    final fields = {
      for (final k in [
        'name',
        'registration_no',
        'industry',
        'website',
        'description',
        'location',
      ])
        k: company![k],
    };
    final body = await editRecord(
      context,
      'Company profile',
      fields,
      requiredFields: {'name'},
    );
    if (body == null || !mounted) return;
    await act(() async {
      final row = await call('/company', method: 'PUT', body: body);
      if (mounted) setState(() => company = row as Map);
    });
  }

  Future<void> editJob([Map? job]) async {
    final fields = <String, dynamic>{
      'title': '',
      'description': '',
      'location': null,
      'work_type': 'full_time',
      'work_mode': 'on_site',
      'experience_level': 'entry',
      'required_skills': <String>[],
      'education_requirement': null,
      'industry': null,
      'vacancy_count': 1,
      'application_deadline': null,
    };
    if (job != null) {
      for (final key in fields.keys) {
        fields[key] = job[key];
      }
    }
    final body = await editRecord(
      context,
      job == null ? 'Post a job' : 'Edit job',
      fields,
      requiredFields: {'title'},
      numbers: {'vacancy_count'},
      lists: {'required_skills'},
      choices: {
        'work_type': [
          'full_time',
          'part_time',
          'contract',
          'internship',
          'temporary',
        ],
        'work_mode': ['on_site', 'remote', 'hybrid'],
        'experience_level': ['entry', 'junior', 'mid', 'senior', 'lead'],
      },
    );
    if (body == null || !mounted) return;
    await act(() async {
      final saved = await call(
        job == null ? '/jobs' : '/jobs/${job['id']}',
        method: job == null ? 'POST' : 'PUT',
        body: body,
      ) as Map;
      // every saved draft is checked right away; the findings are only shown here
      final findings = await call('/jobs/${saved['id']}/check', method: 'POST');
      check = {'job': saved['title'], ...findings as Map};
      await refresh();
    });
  }

  Future<void> setAutoReports(bool enabled) async {
    if (!await confirmJobAction(
      context,
      enabled ? 'Prepare reports automatically?' : 'Stop automatic reports?',
      enabled
          ? 'A rules-only evidence report is prepared for every new application, in arrival order, acting as you. It never ranks, filters or contacts anyone. Model help still needs you to open a report.'
          : 'New applications will wait until someone prepares a report.',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      final result = await call(
        '/company/auto-reports',
        method: 'PUT',
        body: {'enabled': enabled},
      );
      if (mounted) setState(() => autoReports = result as Map);
    });
  }

  Future<void> jobAction(Map job, String action) async {
    if (!await confirmJobAction(
      context,
      '${words(action)} job?',
      '${job['title']}',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      await call(
        '/jobs/${job['id']}${action == 'delete' ? '' : '/$action'}',
        method: action == 'delete' ? 'DELETE' : 'POST',
      );
      await refresh();
    });
  }

  Future<void> changeStatus(String next, {bool confirmed = false}) async {
    String? reason;
    if (next == "rejected") {
      reason = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text("Choose a rejection reason"),
          children: [
            for (final reason in [
              "skills",
              "experience",
              "availability",
              "role_closed",
              "other_candidate",
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, reason),
                child: Text(words(reason)),
              ),
          ],
        ),
      );
      if (reason == null || !mounted) return;
    }
    if (!confirmed &&
        !await confirmJobAction(
          context,
          'Change application status?',
          'Set status to ${words(next)}?',
        )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      await call(
        '/applications/${widget.id}/status',
        method: 'PUT',
        body: {'status': next, 'rejection_reason': ?reason},
      );
      await refresh();
    });
    if (mounted && detail != null) await emailCandidate();
  }

  // the recruiter sees the exact email and nothing goes out without their click
  Future<void> emailCandidate() async {
    Map? draft;
    await act(() async {
      draft = await call('/applications/${widget.id}/email') as Map;
    });
    final d = draft;
    if (!mounted || d == null) return;
    if (d['available'] != true) {
      setState(
        () => notice =
            'Email is not set up on this server, so no email was sent.',
      );
      return;
    }
    if (d['history_id'] == null) {
      setState(() => notice = 'There is no status change to email about yet.');
      return;
    }
    if (d['sent'] == true) {
      setState(() => notice = 'An email about this change was already sent.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send this email?'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: SelectableText('Subject: ${d['subject']}\n\n${d['body']}'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Do not send'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send this email'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await act(() async {
      await call(
        '/applications/${widget.id}/email',
        method: 'POST',
        body: {
          'history_id': d['history_id'],
          'subject': d['subject'],
          'body': d['body'],
        },
      );
      if (mounted) setState(() => notice = 'The email is on its way.');
    });
  }

  Future<void> interview() async {
    final fields = <String, dynamic>{
      'interview_at': '',
      'interview_mode': 'video',
      'interview_place': null,
      'interview_link': null,
      'interview_note': null,
    };
    final body = await editRecord(
      context,
      'Schedule interview',
      fields,
      requiredFields: {'interview_at'},
      choices: {
        'interview_mode': ['on_site', 'phone', 'video'],
      },
    );
    if (body == null || !mounted) return;
    if (!await confirmJobAction(
      context,
      'Save interview?',
      '${body['interview_at']} · ${body['interview_mode']}',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      await call(
        '/applications/${widget.id}/interview',
        method: 'PUT',
        body: body,
      );
      await refresh();
    });
    if (mounted && detail != null) await emailCandidate();
  }

  Future<void> resume() async {
    http.Response? downloaded;
    await act(() async {
      final path = Uri(
        path: '/recruiter/applications/${widget.id}/resume',
        queryParameters: {'company_id': companyId!},
      );
      downloaded = await api.api.send(path.toString(), absolute: true);
    });
    final response = downloaded;
    if (!mounted || response == null) return;
    final mime =
        response.headers['content-type']?.split(';').first ??
        'application/octet-stream';
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Submitted resume'),
        content: SizedBox(
          width: 850,
          height: 600,
          child: ['application/pdf', 'text/plain'].contains(mime)
              ? ResumeViewer(bytes: response.bodyBytes, mime: mime)
              : const Text('Download this document to view its format.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () async {
              await FilePicker.saveFile(
                fileName: mime == 'application/pdf' ? 'resume.pdf' : 'resume',
                bytes: response.bodyBytes,
              );
            },
            child: const Text('Download resume'),
          ),
        ],
      ),
    );
  }

  Future<void> prepare() async {
    await act(() async {
      final data = await call(
        '/applications/${widget.id}/report',
        method: 'POST',
      );
      if (mounted) setState(() => report = data as Map);
    });
    if (mounted && report != null) {
      GoRouter.maybeOf(context)
          ?.go('/recruiter/applicants/${widget.id}?report=${report!['id']}');
    }
  }

  Future<void> draftRequest([Map? request]) async {
    final body = await editRecord(
      context,
      'Evidence request draft',
      {'content': request?['draft'] ?? ''},
      requiredFields: {'content'},
    );
    if (body == null || !mounted) return;
    await act(() async {
      await call(
        '/applications/${widget.id}/requests${request == null ? '' : '/${request['id']}'}',
        method: request == null ? 'POST' : 'PUT',
        body: {...body, 'expected_version': request?['version'] ?? 1},
      );
      await refresh();
    });
  }

  Future<void> approve(Map request) async {
    if (!await confirmJobAction(
      context,
      'Approve and share this exact request?',
      '${request['draft']}\nVersion ${request['version']}',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      final approval = await call(
        '/applications/${widget.id}/requests/${request['id']}/approve',
        method: 'POST',
        body: {
          'expected_version': request['version'],
          'exact_draft': request['draft'],
          'expiry': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 10))
              .toIso8601String(),
        },
      ) as Map;
      await call(
        '/applications/${widget.id}/requests/${request['id']}/share',
        method: 'POST',
        body: {'approval_id': approval['id']},
      );
      await refresh();
    });
  }

  Widget button(
    String text,
    void Function() action, {
    bool enabled = true,
    bool primary = false,
  }) => AvailableAction(
    label: text,
    onPressed: busy || !enabled ? null : action,
    primary: primary,
    destructive: text.startsWith('Reject'),
  );

  Widget jobList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (jobs.isEmpty && !busy && error == null)
        const JobEmptyState(
          title: 'No jobs yet.',
          message:
              'Post a job when your company is ready to receive applications.',
        ),
      for (final row in jobs)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardHeader(title: '${row['title']}'),
                statusChip(row['status']),
                KeyFactsGrid(
                  facts: {
                    'Location': row['location'],
                    'Work mode': words(row['work_mode']),
                    'Closing date': row['application_deadline'] == null
                        ? null
                        : displayDate(row['application_deadline']),
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  children: [
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Edit job',
                        () => editJob(row as Map),
                        enabled: ['draft', 'rejected'].contains(row['status']),
                      ),
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Check draft',
                        () => act(() async {
                          final data = await call(
                            '/jobs/${row['id']}/check',
                            method: 'POST',
                          );
                          if (mounted) {
                            setState(
                              () =>
                                  check = {'job': row['title'], ...data as Map},
                            );
                          }
                        }),
                      ),
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Submit for review',
                        primary: true,
                        () => jobAction(row as Map, 'submit'),
                        enabled: ['draft', 'rejected'].contains(row['status']),
                      ),
                    if (row['status'] == 'published')
                      button(
                        'Close job',
                        () => jobAction(row as Map, 'close'),
                        enabled: row['status'] == 'published',
                      ),
                    if (row['status'] == 'closed')
                      button(
                        'Reopen job',
                        primary: true,
                        () => jobAction(row as Map, 'reopen'),
                        enabled: row['status'] == 'closed',
                      ),
                    if (row['status'] == 'draft')
                      button(
                        'Delete draft',
                        () => jobAction(row as Map, 'delete'),
                        enabled: row['status'] == 'draft',
                      ),
                    button(
                      'Applicants',
                      primary: ![
                        'draft',
                        'rejected',
                        'closed',
                      ].contains(row['status']),
                      () =>
                          context.go('/recruiter/applicants?job=${row['id']}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (check != null) ...[
        Text('Draft check: ${check!['job']}'),
        const Text(
          'Findings are for your company to review. They do not verify a job or remove it from view.',
        ),
        if ((check!['findings'] as List).isEmpty)
          const Text('No issues found in this check.'),
        for (final f in check!['findings'] as List)
          Text('${f['level']}: ${f['text']} ${f['why']}'),
      ],
      Row(
        children: [
          button('Previous jobs', () {
            jobOffset -= 20;
            load();
          }, enabled: jobOffset > 0),
          button('Next jobs', () {
            jobOffset += 20;
            load();
          }, enabled: jobs.length == 20),
        ],
      ),
    ],
  );

  int evidenceShown(Map a) => (a['skills'] as List? ?? [])
      .where(
        (skill) => [
          'verified',
          'documented',
          'self_reported',
        ].contains(skill['evidence_level']),
      )
      .length;

  Widget applicantList() {
    final filtered = arrivals
        .where((a) => status == null || a['status'] == status)
        .length;
    final selected = selectedApplicant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 320,
            child: DropdownButtonFormField<String>(
              key: ValueKey(selectedJob),
              initialValue: selectedJob,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Job'),
              items: [
                for (final j in jobs)
                  DropdownMenuItem(
                    value: '${j['id']}',
                    child: Text(
                      '${j['title']}${j['id'] == selectedJob ? ' · ${arrivals.length} applicants' : ''}',
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      selectedJob = v;
                      offset = 0;
                      load();
                    },
            ),
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final stage in [
              null,
              'applied',
              'under_review',
              'shortlisted',
              'interview',
              'offer',
              'hired',
              'rejected',
              'withdrawn',
            ])
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: status == stage
                      ? const Color(0xFF111827)
                      : Colors.white,
                  foregroundColor: status == stage
                      ? Colors.white
                      : const Color(0xFF111827),
                ),
                onPressed: busy
                    ? null
                    : () {
                        status = stage;
                        offset = 0;
                        load();
                      },
                child: Text(
                  '${stage == null ? 'All' : fieldLabel(stage)} ${stage == null ? arrivals.length : arrivals.where((a) => a['status'] == stage).length}',
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Applicants in arrival order. Nothing is ranked or hidden by a score.',
        ),
        if (widget.page == 'interviews')
          const Text(
            'Open an application to review or schedule an interview. Saving a schedule does not send an invitation.',
          ),
        const SizedBox(height: 16),
        TwoPane(
          main: ReviewDataTable(
            headings: [
              'Applicant',
              'Applied date',
              'Stage',
              if (widget.page == 'interviews')
                'Interview date'
              else
                'Skill evidence',
            ],
            total: filtered,
            start: offset,
            onPrevious: !busy && offset > 0
                ? () {
                    offset -= 6;
                    load();
                  }
                : null,
            onNext: !busy && offset + applicants.length < filtered
                ? () {
                    offset += 6;
                    load();
                  }
                : null,
            rows: [
              for (final a in applicants)
                [
                  SizedBox(
                    width: 180,
                    child: InkWell(
                      onTap: () => setState(() => selectedApplicant = a as Map),
                      child: NameCell(
                        name:
                            '${a['applicant_name'] ?? 'Applicant unavailable'}',
                        subtitle: '${a['location'] ?? ''}',
                      ),
                    ),
                  ),
                  Text(displayDate(a['applied_at'])),
                  statusChip(a['status']),
                  if (widget.page == 'interviews')
                    Text(
                      (a['interview'] as Map?)?['interview_at'] == null
                          ? 'Not scheduled'
                          : displayDate(a['interview']['interview_at']),
                    )
                  else
                    SizedBox(
                      width: 150,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${evidenceShown(a as Map)} of ${(a['skills'] as List? ?? []).length} skills shown',
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            minHeight: 3,
                            value: (a['skills'] as List? ?? []).isEmpty
                                ? 0
                                : evidenceShown(a) /
                                      (a['skills'] as List).length,
                          ),
                        ],
                      ),
                    ),
                ],
            ],
          ),
          side: selected == null
              ? const Text('Choose an applicant to preview.')
              : GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InitialsAvatar(
                        name:
                            '${selected['applicant_name'] ?? 'Applicant unavailable'}',
                        size: 64,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${selected['applicant_name'] ?? 'Applicant unavailable'}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      statusChip(selected['status']),
                      for (final skill in selected['skills'] as List? ?? [])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '${skill['skill']}: ${fieldLabel('${skill['evidence_level']}')}',
                          ),
                        ),
                      Text('Applied ${displayDate(selected['applied_at'])}'),
                      if (widget.page == 'interviews')
                        recordText(selected['interview'] as Map, [
                          'interview_at',
                          'interview_mode',
                          'interview_place',
                          'interview_link',
                        ]),
                      const SizedBox(height: 16),
                      button(
                        'Open application',
                        () => context.go(
                          '/recruiter/applicants/${selected['id']}',
                        ),
                        primary: true,
                      ),
                    ],
                  ),
                ),
        ),
        if (!busy && applicants.isEmpty && error == null)
          const JobEmptyState(
            title: 'No applicants for this selection.',
            message:
                'Choose another job or status, or return when someone applies.',
          ),
        Wrap(
          spacing: 8,
          children: [
            button('Previous jobs', () {
              jobOffset -= 20;
              selectedJob = null;
              load();
            }, enabled: jobOffset > 0),
            button('Next jobs', () {
              jobOffset += 20;
              selectedJob = null;
              load();
            }, enabled: jobs.length == 20),
          ],
        ),
      ],
    );
  }

  Widget applicationDetail() {
    if (detail == null) {
      return const Text('Choose an application to view its evidence.');
    }
    final a = detail!['application'] as Map;
    final ended = ['hired', 'rejected', 'withdrawn'].contains(a['status']);
    final next = {
      'applied': 'under_review',
      'under_review': 'shortlisted',
      'shortlisted': 'interview',
      'interview': 'offer',
      'offer': 'hired',
    }[a['status']];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () =>
                context.go('/recruiter/applicants?job=${a['job_id']}'),
            child: Text(
              'Back to applicants for ${a['job_title'] ?? 'this job'}',
            ),
          ),
        ),
        Row(
          children: [
            InitialsAvatar(
              name: '${a['applicant_name'] ?? 'Applicant unavailable'}',
              size: 64,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: PageHeader(
                kicker:
                    '${a['job_title'] ?? 'Job unavailable'} · applied ${displayDate(a['applied_at'])}',
                title: '${a['applicant_name'] ?? 'Applicant unavailable'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          children: [
            button('View resume', resume),
            button('Reject…', () => changeStatus('rejected'), enabled: !ended),
          ],
        ),
        StageStepper(
          current: fieldLabel('${a['status']}'),
          next: next == null ? null : fieldLabel(next),
          enabled: !ended && !busy,
          onMove: (label) => next == 'interview'
              ? interview()
              : changeStatus(next!, confirmed: true),
        ),
        const Text(
          'The next stage is highlighted. Moving a stage asks you to confirm and is recorded in the history.',
        ),
        const SizedBox(height: 24),
        TwoPane(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(title: 'Skill evidence'),
              ReviewDataTable(
                headings: const [
                  'Required skill',
                  'Evidence',
                  'Where it was found',
                ],
                total: (detail!['skills'] as List).length,
                rows: [
                  for (final skill in detail!['skills'] as List)
                    [
                      Text('${skill['skill']}'),
                      StatusChip(
                        label: fieldLabel('${skill['evidence_level']}'),
                      ),
                      SizedBox(
                        width: 200,
                        child: Text(
                          '${skill['proof'] ?? 'Not in the resume or profile'}',
                        ),
                      ),
                    ],
                ],
              ),
              const Text(
                'Prepared automatically from the submitted evidence. It never ranks or hides applicants.',
              ),
              const SizedBox(height: 20),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'Cover note'),
                    Text('${a['cover_note'] ?? 'No cover note provided.'}'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'History'),
                    if (history.isEmpty)
                      Text('Applied · ${displayDate(a['applied_at'])}'),
                    for (final h in history)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          '● ${fieldLabel('${h['to_status'] ?? h['status'] ?? ''}')} · ${displayDate(h['changed_at'])}',
                        ),
                      ),
                  ],
                ),
              ),
              recordText(a, [
                'interview_at',
                'interview_mode',
                'interview_place',
                'interview_link',
                'interview_note',
              ]),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (next != null && !ended)
                NextStepCard(
                  sentence: next == 'interview'
                      ? 'Arrange an interview with this applicant.'
                      : 'Continue reviewing this application.',
                  action: next == 'interview'
                      ? 'Schedule interview'
                      : 'Move to ${fieldLabel(next)}',
                  onPressed: busy
                      ? null
                      : () => next == 'interview'
                            ? interview()
                            : changeStatus(next),
                ),
              const SizedBox(height: 20),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CardHeader(title: 'Help from the assistant'),
                    const Text(
                      'Nothing is sent until you read the exact text and approve it.',
                    ),
                    button(
                      'Email candidate',
                      emailCandidate,
                      enabled:
                          a['status'] != 'applied' &&
                          a['status'] != 'withdrawn',
                    ),
                    if (notice != null) Text(notice!),
                    button('Prepare evidence report', prepare),
                    if (report != null) ...[
                      Text('${report!['marker']}'),
                      Text('Report status: ${words(report!['status'])}'),
                      if (report!['report'] != null)
                        reportText(report!['report']),
                      if (report!['draft'] != null)
                        reportText(report!['draft']),
                      button(
                        'Refresh report',
                        () => act(() async {
                          final data = await call(
                            '/applications/${widget.id}/report/${report!['id']}',
                          );
                          if (mounted) setState(() => report = data as Map);
                        }),
                      ),
                      button(
                        'Prepare request from report',
                        () => act(() async {
                          await call(
                            '/applications/${widget.id}/report/${report!['id']}/request',
                            method: 'POST',
                            body: {'expected_version': report!['version']},
                          );
                          await refresh();
                        }),
                        enabled: report!['draft'] != null && !ended,
                      ),
                    ],
                    button(
                      'Draft evidence request',
                      () => draftRequest(),
                      enabled: !ended,
                    ),
                    for (final r in requests)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${r['draft']}'),
                              Text('Version ${r['version']}'),
                              Text(
                                r['shared_at'] == null
                                    ? 'Private draft'
                                    : 'Shared with candidate',
                              ),
                              if (r['reply'] != null)
                                Text('Candidate response: ${r['reply']}'),
                              Wrap(
                                children: [
                                  if (r['run_id'] != null)
                                    button(
                                      'Open preparation report',
                                      () => act(() async {
                                        final data = await call(
                                          '/applications/${widget.id}/report/${r['run_id']}',
                                        );
                                        if (mounted) {
                                          setState(() => report = data as Map);
                                        }
                                      }),
                                    ),
                                  button(
                                    'Edit request',
                                    () => draftRequest(r as Map),
                                    enabled: !ended && r['shared_at'] == null,
                                  ),
                                  button(
                                    'Approve and share',
                                    () => approve(r as Map),
                                    enabled: !ended && r['shared_at'] == null,
                                  ),
                                  if (report != null &&
                                      r['run_id'] == report!['id'])
                                    button(
                                      'Continue report with response',
                                      () => act(() async {
                                        final data = await call(
                                          '/applications/${widget.id}/report/${report!['id']}/continue',
                                          method: 'POST',
                                          body: {
                                            'request_id': r['id'],
                                            'expected_version':
                                                report!['version'],
                                          },
                                        );
                                        if (mounted) {
                                          setState(() => report = data as Map);
                                        }
                                      }),
                                      enabled: r['replied_at'] != null,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              GlassCard(
                child: Row(
                  children: [
                    const Expanded(child: Text('Reference')),
                    OutlinedButton(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: '${a['id']}')),
                      child: const Text('Copy'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget companyProfile() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GlassCard(
        radius: 20,
        padding: const EdgeInsets.all(28),
        child: Row(
          children: [
            InitialsAvatar(name: '${company!['name']}', size: 80, tile: true),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${company!['name']}',
                    style: Theme.of(context).textTheme.displaySmall
                        ?.copyWith(fontSize: 30),
                  ),
                  statusChip(company!['verification_status']),
                  Text(
                    [
                          company!['industry'],
                          company!['location'],
                          company!['website'],
                        ]
                        .where((value) => value != null && '$value'.isNotEmpty)
                        .join(' · '),
                  ),
                ],
              ),
            ),
            button('Edit company', editCompany, primary: true),
          ],
        ),
      ),
      const SizedBox(height: 24),
      TwoPane(
        main: GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHeader(title: 'About'),
              Text('${company!['description'] ?? ''}'),
              const SizedBox(height: 20),
              KeyFactsGrid(
                facts: {
                  'Industry': company!['industry'],
                  'Location': company!['location'],
                  'Registration': company!['registration_no'],
                },
              ),
            ],
          ),
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CardHeader(title: 'Proof of registration'),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.insert_drive_file_outlined),
                    title: Text('Proof details unavailable'),
                  ),
                  statusChip(company!['verification_status']),
                  if (company!['rejection_reason'] != null)
                    Text('${company!['rejection_reason']}'),
                  button('Replace proof', uploadProof),
                  const Text(
                    'One PDF or image up to 10 MB. A new upload replaces the previous proof.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            GlassCard(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: autoReports?['enabled'] == true,
                onChanged: busy || autoReports == null ? null : setAutoReports,
                title: const Text(
                  'Prepare evidence reports when applications arrive',
                ),
                subtitle: Text(
                  autoReports?['enabled'] == true &&
                          autoReports?['by_me'] != true
                      ? 'Turned on by another member of your company.'
                      : 'Rules only, every application, in arrival order. Nothing is sent to candidates.',
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionProvider).isPreview) return widget.preview;
    ref.listen(sessionProvider, (previous, next) {
      company = null;
      memberships = [];
      membershipsLoaded = false;
      jobs = [];
      applicants = [];
      detail = null;
      report = null;
      requests = [];
      error = null;
      busy = false;
      if (!next.isPreview && next.isLoggedIn) {
        Future.microtask(discoverCompanies);
      }
    });
    final selection = ref.watch(companySelectionProvider);
    return JobDataView(
      loading: busy,
      error: error,
      retry: !membershipsLoaded || selection == null ? discoverCompanies : load,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (company == null ||
              !['company', 'detail', 'manage'].contains(widget.page))
            PageHeader(
              kicker: '${company?['name'] ?? 'Recruiter'}',
              trailing: selection == null || error != null
                  ? null
                  : switch (widget.page) {
                      'home' || 'jobs' || 'new' => button(
                        'Post a job',
                        () => editJob(),
                        primary: true,
                      ),
                      'edit' when jobs.isNotEmpty => button(
                        'Edit job',
                        () => editJob(jobs.first as Map),
                        primary: true,
                      ),
                      'interviews' => button(
                        'Refresh schedules',
                        load,
                        primary: true,
                      ),
                      _ => null,
                    },
              subtitle: switch (widget.page) {
                'applicants' => 'Review applications in arrival order.',
                'home' => 'See your company details and open the jobs you are hiring for.',
                'jobs' => 'Manage drafts, submitted posts and published jobs.',
                'new' ||
                'edit' => 'Review the posting before submitting it for review.',
                'interviews' =>
                  'Find interview-stage applicants and review their schedules.',
                'company' =>
                  'Manage the details job seekers see about your company.',
                'detail' ||
                'manage' => 'Review the evidence and choose the next step.',
                _ => 'Manage your jobs and review applications.',
              },
              title: switch (widget.page) {
                'home' => 'Hiring at a glance',
                'company' => 'Company profile',
                'new' => 'Post a job',
                'edit' => 'Edit job',
                'applicants' => 'Applicants',
                'interviews' => 'Interviews',
                'detail' || 'manage' => 'Application review',
                _ => 'Job posts',
              },
            ),
          if (widget.page == 'home')
            const Align(
              alignment: Alignment.centerLeft,
              child: ServerStatusChip(),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (membershipsLoaded && memberships.isEmpty && error == null)
            const Text(
              'Your account is not linked to a company yet. Ask your administrator.',
            ),
          if (memberships.length > 1)
            DropdownButtonFormField<String>(
              key: ValueKey(selection),
              initialValue: selection,
              decoration: const InputDecoration(labelText: 'Company'),
              items: [
                for (final row in memberships)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (id) {
                      if (id != null) chooseCompany(id);
                    },
            ),
          if (selection != null) ...[
            if (company != null &&
                !['company', 'detail', 'manage'].contains(widget.page))
              statusChip(company!['verification_status']),
            if (widget.page == 'home' && company != null)
              FactsCard(
                facts: {
                  'Company': company!['name'],
                  'Industry': company!['industry'],
                  'Location': company!['location'],
                },
              ),
            if (company != null)
              switch (widget.page) {
                'company' => companyProfile(),
                'applicants' || 'interviews' => applicantList(),
                'detail' || 'manage' => applicationDetail(),
                _ => jobList(),
              },
          ],
        ],
      ),
    );
  }
}
