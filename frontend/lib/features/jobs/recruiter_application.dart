part of 'recruiter_workspace.dart';

extension _RecruiterApplication on _RecruiterState {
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
      if (mounted) _showNotice('The email is on its way.');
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
      '${displayDate(body['interview_at'])} · ${fieldLabel(body['interview_mode'])}',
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
            child: const Text('Download original file'),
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
              const SizedBox(height: Gaps.card),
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
                      Text('Report status: ${fieldLabel(report!['status'])}'),
                      if (report!['status'] == 'failed')
                        const Text(
                          'The evidence report could not be prepared.',
                        ),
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
      ],
    );
  }
}
