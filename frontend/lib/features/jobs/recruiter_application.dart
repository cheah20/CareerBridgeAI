part of 'recruiter_workspace.dart';

extension _RecruiterApplication on _RecruiterState {
  Future<void> moveApplication(String applicationId, String next) async {
    if (busy) return;
    if (next == 'interview') {
      await interview(applicationId: applicationId);
    } else {
      await changeStatus(next, applicationId: applicationId);
    }
  }

  Future<void> changeStatus(
    String next, {
    bool confirmed = false,
    String? applicationId,
  }) async {
    final id = applicationId ?? widget.id;
    String? reason;
    if (next == "rejected") {
      reason = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const ModalTitle('Choose a rejection reason'),
          children: [
            for (final reason in [
              "skills",
              "experience",
              "availability",
              "role_closed",
              "other_candidate",
              "missing_certificate",
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, reason),
                child: Text(fieldLabel(reason)),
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
        '/applications/$id/status',
        method: 'PUT',
        body: {'status': next, 'rejection_reason': ?reason},
      );
      await refresh();
    });
    if (mounted && detail != null) await emailCandidate();
  }

  // The recruiter sees the exact email; nothing goes out without their click.
  Future<void> emailCandidate() async {
    Map? draft;
    await act(() async {
      draft = await call('/applications/${widget.id}/email') as Map;
    });
    final d = draft;
    if (!mounted || d == null) return;
    if (d['available'] != true) {
      _showNotice('Email is not set up on this server, so no email was sent.');
      return;
    }
    if (d['history_id'] == null) {
      _showNotice('There is no status change to email about yet.');
      return;
    }
    if (d['sent'] == true) {
      _showNotice('An email about this change was already sent.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const ModalTitle('Send this email?'),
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
      if (mounted) _showNotice('The email is on its way.');
    });
  }

  Future<void> interview({String? applicationId}) async {
    final id = applicationId ?? widget.id;
    final fields = <String, dynamic>{
      'interview_at': null,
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
      dateTimes: {'interview_at'},
      labels: {
        'interview_at': 'Interview date',
        'interview_mode': 'Interview type',
        'interview_place': 'Place (for on-site interviews)',
        'interview_link': 'Meeting link (Google Meet, Zoom or Teams)',
        'interview_note': 'Notes for candidate (optional, included in the email)',
      },
      choices: {
        'interview_mode': ['on_site', 'phone', 'video'],
      },
    );
    if (body == null || !mounted) return;
    if (!await confirmJobAction(
      context,
      'Save interview?',
      '${displayDate(body['interview_at'])} · ${fieldLabel(body['interview_mode'])}',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      await call(
        '/applications/$id/interview',
        method: 'PUT',
        body: body,
      );
      await refresh();
    });
    if (mounted && detail != null) await emailCandidate();
  }

  Future<void> downloadResume() async {
    final file = resumeFile;
    if (file == null) return;
    final mime = file.headers['content-type']?.split(';').first;
    await FilePicker.saveFile(
      fileName:
          const {
            'application/pdf': 'resume.pdf',
            'image/png': 'resume.png',
            'image/jpeg': 'resume.jpg',
            'image/webp': 'resume.webp',
            'text/plain': 'resume.txt',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
                'resume.docx',
          }[mime] ??
          'resume',
      bytes: file.bodyBytes,
    );
  }

  // Text loads first, so a removed or unreadable file still leaves extracted text.
  Future<(Map?, http.Response?, String?)> fetchResume() async {
    final Map info;
    try {
      info = await call('/applications/${widget.id}/resume/text') as Map;
    } catch (err) {
      return (null, null, errorText(err));
    }
    if (info['file_removed'] == true) return (info, null, null);
    try {
      final path = Uri(
        path: '/recruiter/applications/${widget.id}/resume',
        queryParameters: {'company_id': companyId!},
      );
      return (info, await api.api.send(path.toString(), absolute: true), null);
    } catch (err) {
      return (info, null, errorText(err));
    }
  }

  Widget resumePanel() {
    final info = resumeInfo;
    final file = resumeFile;
    final mime =
        file?.headers['content-type']?.split(';').first ??
        '${info?['mime_type'] ?? ''}';
    final text = '${info?['text'] ?? ''}'.trim();
    final Widget body;
    if (info == null) {
      body = Text(resumeError ?? 'The resume could not be loaded.');
    } else if (file != null && ['application/pdf', 'text/plain'].contains(mime)) {
      body = SizedBox(
        height: 640,
        child: ResumeViewer(bytes: file.bodyBytes, mime: mime),
      );
    } else if (file != null && mime.startsWith('image/')) {
      body = SizedBox(
        height: 640,
        child: InteractiveViewer(
          child: Image.memory(
            file.bodyBytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text(
              'This image could not be shown. Download the original file.',
            ),
          ),
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            info['file_removed'] == true
                ? 'The original file was removed after analysis. This is the text we extracted from it.'
                : resumeError != null
                ? 'The original file could not be loaded. This is the text we extracted from it.'
                : 'This file type cannot be shown here. This is the text we extracted from it.',
          ),
          const SizedBox(height: 12),
          SelectableText(text.isEmpty ? 'No text could be read from this resume.' : text),
        ],
      );
    }
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Submitted resume'),
          if (info != null && resumeError != null) Text(resumeError!),
          body,
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: button('Download original file', downloadResume, enabled: file != null),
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
      if (mounted) report = data as Map;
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
                contextStatus: statusChip(company!['verification_status']),
                kicker:
                    '${company!['name']} · ${a['job_title'] ?? 'Job unavailable'} · applied ${displayDate(a['applied_at'])}',
                title: '${a['applicant_name'] ?? 'Applicant unavailable'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          children: [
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
          mainFlex: 5,
          sideFlex: 4,
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              resumePanel(),
              const SizedBox(height: Gaps.card),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'Cover note'),
                    Text('${a['cover_note'] ?? 'No cover note provided.'}'),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.card),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'Application status history'),
                    if (history.isEmpty)
                      Text('Applied · ${displayDate(a['applied_at'])}')
                    else
                      ReviewDataTable(
                        headings: const ['Date', 'Change', 'Changed by'],
                        total: history.length,
                        rows: [
                          for (final h in history)
                            [
                              Text(displayDate(h['changed_at'])),
                              Text(
                                h['from_status'] == null
                                    ? fieldLabel('${h['to_status'] ?? ''}')
                                    : '${fieldLabel('${h['from_status']}')} → ${fieldLabel('${h['to_status']}')}',
                              ),
                              Text(fieldLabel('${h['changed_by'] ?? 'system'}')),
                            ],
                        ],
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
              const SizedBox(height: Gaps.card),
              ApplicantAsk(applicationId: '${a['id']}'),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MatchBreakdown(
                      match: detail!['match'] as int?,
                      skills: detail!['skills'] as List,
                    ),
                    const Divider(height: 32),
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
                              child:
                                  evidenceSource(skill) == null &&
                                      skill['related'] is Map
                                  ? CloseMatchNote(related: skill['related'])
                                  : Text(
                                      evidenceSource(skill) == null
                                          ? 'Not in the resume or profile'
                                          : '${evidenceSource(skill)}: ${skill['proof']}',
                                    ),
                            ),
                          ],
                      ],
                    ),
                    const Text(
                      'Prepared automatically from the submitted evidence. It never ranks or hides applicants.',
                    ),
                  ],
                ),
              ),
              if (next != null && !ended) ...[
                const SizedBox(height: Gaps.card),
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
              ],
              const SizedBox(height: Gaps.card),
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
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
                      Text('Report status: ${fieldLabel(report!['status'])}'),
                      if (report!['status'] == 'failed')
                        const Text(
                          'The evidence report could not be prepared.',
                        ),
                      if (report!['draft'] != null)
                        reportText(report!['draft']),
                      button(
                        'Refresh report',
                        () => act(() async {
                          final data = await call(
                            '/applications/${widget.id}/report/${report!['id']}',
                          );
                          if (mounted) report = data as Map;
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
                    for (final r in requests) ...[
                      const SizedBox(height: Gaps.card),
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
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (r['run_id'] != null)
                                    button(
                                      'Open preparation report',
                                      () => act(() async {
                                        final data = await call(
                                          '/applications/${widget.id}/report/${r['run_id']}',
                                        );
                                        if (mounted) {
                                          report = data as Map;
                                        }
                                      }),
                                    ),
                                  button(
                                    'Edit request',
                                    () => draftRequest(r as Map),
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
                                          report = data as Map;
                                        }
                                      }),
                                      enabled: r['replied_at'] != null,
                                    ),
                                  button(
                                    'Approve and share',
                                    () => approve(r as Map),
                                    primary: true,
                                    enabled: !ended && r['shared_at'] == null,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Gaps.card),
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
        if (report?['report'] is Map) ...[
          const SizedBox(height: Gaps.card),
          EvidenceReport(report: report!['report'] as Map),
        ],
      ],
    );
  }
}
