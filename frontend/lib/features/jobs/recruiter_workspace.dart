import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/status_palette.dart';
import '../../core/layout/breakpoints.dart';

import '../../core/widgets/confirm.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/first_run.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/pill_tabs.dart';
import '../../core/widgets/record_widgets.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../app/theme/glass_tokens.dart';
import '../auth/session.dart';
import '../shell/server_status.dart';
import '../../core/widgets/page_parts.dart';
import '../recruiter/job_form_page.dart';
import '../recruiter/recruiter_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';
import 'applicant_ask.dart';
import 'applicant_board.dart';
import 'evidence_report.dart';
import 'match_breakdown.dart';
import 'record_form.dart';
import '../admin/exports_page.dart';
import 'resume_viewer.dart';
part 'recruiter_company.dart';
part 'recruiter_jobs.dart';
part 'recruiter_application.dart';
part 'recruiter_applicants.dart';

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
  bool companyEditTab = false;
  String? uploadedProofCompany;
  String? uploadedProofName;
  List jobs = [];
  List applicants = [];
  List arrivals = [];
  Map? selectedApplicant;
  // Applicant list: arrival order unless the recruiter sorts by match.
  String sort = 'arrival';
  bool boardView = false;
  String band = 'all';
  String education = 'all';
  String experience = 'all';
  String skillWords = '';
  final skillField = TextEditingController();
  Map? detail;
  Map? resumeInfo;
  http.Response? resumeFile;
  String? resumeError;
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

  void _showNotice(String message) {
    if (mounted) setState(() => notice = message);
  }

  void _selectApplicant(Map applicant) {
    setState(() => selectedApplicant = applicant);
  }

  void setBoardView(bool value) => setState(() => boardView = value);
  void setCompanyEdit(bool value) => setState(() => companyEditTab = value);
  void hideCheck() => setState(() => check = null);

  // Filters and sorting work on loaded rows, so no new request is made.
  void _refilter([void Function()? change]) {
    change?.call();
    setState(() {
      applicants = shownApplicants().skip(offset).take(6).toList();
      selectedApplicant = applicants.isEmpty ? null : applicants.first as Map;
    });
  }

  @override
  void dispose() {
    skillField.dispose();
    super.dispose();
  }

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
      resumeInfo = null;
      resumeFile = null;
      resumeError = null;
      report = null;
      check = null;
      requests = [];
      offset = 0;
      selectedJob = widget.jobId;
      status = widget.page == 'interviews' ? 'interview' : null;
      if (companyId != null && !ref.read(sessionProvider).isPreview) load();
    }
  }

  Future<void> act(
    Future<void> Function() action, {
    bool showDetail = false,
  }) async {
    if (busy) return;
    final session = ref.read(sessionProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (err) {
      if (mounted && ref.read(sessionProvider) == session) {
        setState(() {
          error = showDetail ? errorText(err) : 'The service could not complete this action. Check your access and try again.';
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
    if (widget.page == 'new') {
      if (current()) setState(() => company = profile);
      return;
    }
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
      // The file does not change while the page is open, so reuse the loaded copy.
      final (info, file, failed) = resumeInfo == null
          ? await fetchResume()
          : (resumeInfo, resumeFile, resumeError);
      if (current()) {
        setState(() {
          company = profile;
          detail = data;
          history = changes;
          requests = questions;
          resumeInfo = info;
          resumeFile = file;
          resumeError = failed;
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
      arrivals = await api.all(
        '/recruiter/jobs/$selectedJob/applicant-match',
        company: companyId,
      );
      people = shownApplicants().skip(offset).take(6).toList();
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

  Future<void> exportApplicants() async {
    try {
      final rows = await downloadExport(
        ref,
        '/recruiter/exports/applicants',
        company: ref.read(companySelectionProvider),
      );
      _showNotice(
        'Downloaded $rows ${rows == 1 ? 'application' : 'applications'}.',
      );
    } catch (err) {
      _showNotice(errorText(err));
    }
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
    destructive:
        text.startsWith('Reject') ||
        text == 'Delete draft' ||
        text == 'Close job',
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
          if (widget.page == 'new' && company == null)
            const PageHeader(kicker: 'Recruiter', title: 'Post a job'),
          if (widget.page != 'new' &&
              (company == null ||
                  !['company', 'detail', 'manage'].contains(widget.page)))
            PageHeader(
              kicker: widget.page == 'home'
                  ? ''
                  : '${company?['name'] ?? 'Recruiter'}',
              contextStatus: widget.page == 'home' || company == null
                  ? null
                  : statusChip(company!['verification_status']),
              trailing: selection == null || error != null
                  ? null
                  : switch (widget.page) {
                      // The empty list has its own Post a job button.
                      'home' || 'jobs' when jobs.isNotEmpty => button(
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
                'applicants' => 'Review applications in arrival order. The AI match helps you review; you make the decision.',
                'home' => 'See your company details and open the jobs you are hiring for.',
                'jobs' => 'Manage drafts, submitted posts and published jobs.',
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
              child: ServerStatusChip(showConnected: false),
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
          if (memberships.length > 1) ...[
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
            const SizedBox(height: Gaps.card),
          ],
          if (selection != null) ...[
            if (widget.page == 'home' && company != null) ...[
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardHeader(
                      title: '${company!['name']}',
                      status: statusChip(company!['verification_status']),
                    ),
                    KeyFactsGrid(
                      facts: {
                        'Industry': company!['industry'],
                        'Location': company!['location'],
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.card),
            ],
            if (company != null)
              switch (widget.page) {
                'new' => newJobForm(selection),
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
