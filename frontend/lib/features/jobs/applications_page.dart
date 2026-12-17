import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/confirm.dart';
import '../../core/widgets/first_run.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/record_widgets.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/undo.dart';

import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../seeker/fathiyah_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';
import 'status_timeline.dart';

class ApplicationsPage extends ConsumerStatefulWidget {
  const ApplicationsPage({super.key});
  @override
  ConsumerState<ApplicationsPage> createState() => _ApplicationsState();
}

class _ApplicationsState extends ConsumerState<ApplicationsPage> {
  List rows = [];
  List history = [];
  List requests = [];
  Map? selected;
  String? error;
  bool busy = true;
  int offset = 0;
  bool leaving = false;
  final undo = UndoSlot();
  final pending = <Object?>{};

  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  @override
  void dispose() {
    leaving = true;
    undo.flush();
    super.dispose();
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Applications are unavailable. Please try again.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> load() => act(() async {
    final data = await ref
        .read(jobsApiProvider)
        .call('/seeker/applications?offset=$offset');
    if (mounted) setState(() => rows = data as List);
  });

  Future<void> open(Map row) => act(() async {
    final api = ref.read(jobsApiProvider);
    final id = row['id'];
    final current = await api.call('/seeker/applications/$id') as Map;
    final changes = await api.all('/seeker/applications/$id/history');
    final questions = await api.all('/seeker/applications/$id/requests');
    if (mounted) {
      setState(() {
        selected = current;
        history = changes;
        requests = questions;
      });
    }
  });

  Future<void> reply(Map request) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _EvidenceReplyDialog(
        request: request,
        company: '${selected?['company_name'] ?? ''}',
        job: '${selected?['job_title'] ?? ''}',
      ),
    );
    if (text == null || !mounted) return;
    await act(() async {
      await ref
          .read(jobsApiProvider)
          .call(
            '/seeker/applications/${selected!['id']}/requests/${request['id']}/reply',
            method: 'POST',
            body: {'response': text},
          );
      final data = await ref
          .read(jobsApiProvider)
          .all('/seeker/applications/${selected!['id']}/requests');
      if (mounted) setState(() => requests = data);
    });
  }

  bool canWithdraw(Map row) =>
      !['withdrawn', 'rejected', 'hired'].contains(row['status']);

  List<Map> get shown => [
    for (final row in rows.cast<Map>())
      if (!pending.contains(row['id'])) row,
  ];

  // a DataRow cannot animate its height, so each cell folds on its own
  Widget fold(Map row, Widget child) => UndoRow(
    gone: pending.contains(row['id']),
    child: FadeSlideIn(
      index: rows.indexOf(row),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: child,
        ),
      ),
    ),
  );

  void withdraw(Map row) {
    if (busy) return;
    final id = row['id'];
    final api = ref.read(jobsApiProvider);
    final job = row['job_title'] ?? 'this job';
    // the call goes out when the undo countdown ends, or when the page is left
    setState(() => pending.add(id));
    undo.start(
      context,
      label: 'Application for $job withdrawn',
      back: 'Application for $job restored',
      undo: () => setState(() => pending.remove(id)),
      commit: () async {
        if (!leaving) return send(row);
        try {
          await api.call('/seeker/applications/$id/withdraw', method: 'POST');
        } catch (_) {
          // the page is gone; the row shows again on next load
        }
      },
    );
  }

  Future<void> send(Map row) async {
    await act(() async {
      final data =
          await ref
                  .read(jobsApiProvider)
                  .call(
                    '/seeker/applications/${row['id']}/withdraw',
                    method: 'POST',
                  )
              as Map;
      if (!mounted) return;
      final updated = {
        ...row,
        ...data,
        'job_title': row['job_title'],
        'company_name': row['company_name'],
      };
      setState(() {
        rows = [
          for (final item in rows) item['id'] == row['id'] ? updated : item,
        ];
        if (selected?['id'] == row['id']) selected = updated;
      });
    });
    // after a failure the row comes back
    if (mounted) setState(() => pending.remove(row['id']));
    if (mounted && error == null && selected != null) await open(selected!);
  }

  Widget feedback(Map row) => Container(
    padding: const EdgeInsets.all(SeekerColors.inset),
    color: GlassTokens.of(context).row,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (row['rejection_reason'] != null)
          Text('Reason: ${fieldLabel(row['rejection_reason'])}'),
        if (row['rejection_advice'] != null) ...[
          const Text('Helpful tip'),
          FathiyahMuted('${row['rejection_advice']}'),
        ],
      ],
    ),
  );

  Widget applicationStatus(Map row) {
    final (color, fill) = switch (row['status']) {
      'under_review' => (SeekerColors.amber, SeekerColors.amberFill),
      'interview' => (SeekerColors.accent, SeekerColors.blueFill),
      'rejected' => (SeekerColors.red, SeekerColors.redFill),
      'hired' => (SeekerColors.green, SeekerColors.greenFill),
      _ => (GlassTokens.of(context).textSub, GlassTokens.of(context).row),
    };
    return seekerTag(fieldLabel(row['status']), color, fill);
  }

  @override
  Widget build(BuildContext context) => FathiyahFrame(
    child: JobDataView(
      loading: busy,
      error: error,
      retry: selected == null ? load : () => open(selected!),
      header: PageHeader(
        kicker: selected == null ? '' : 'Applications',
        title: selected == null
            ? 'My Applications'
            : '${selected!['job_title'] ?? 'Job unavailable'}',
        subtitle: selected == null
            ? 'Track your job applications and check their latest status.'
            : 'Review the status history and any requests from the recruiter.',
        trailing: selected == null
            ? rows.isEmpty
                  ? null
                  : FilledButton(
                      onPressed: () => context.go('/seeker/jobs'),
                      child: const Text('Browse jobs'),
                    )
            : OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to applications'),
                onPressed: busy
                    ? null
                    : () {
                        setState(() {
                          selected = null;
                          history = [];
                          requests = [];
                        });
                        load();
                      },
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected == null) ...[
            if (!busy && rows.isEmpty && error == null)
              FirstRun(
                title: 'You have no applications yet.',
                message: 'Browse jobs and choose a role you would like to apply for.',
                label: 'Browse jobs',
                onPressed: () => context.go('/seeker/jobs'),
              ),
            if (rows.isNotEmpty) ...[
              if (offset > 0 || rows.length == 20)
                const FathiyahMuted('Summary for this page'),
              Builder(
                builder: (context) {
                  final tiles = [
                    for (final (label, status) in const [
                      ('Total Applications', null),
                      ('Under Review', 'under_review'),
                      ('Interview', 'interview'),
                      ('Rejected', 'rejected'),
                    ])
                      FathiyahCard(
                          title: label,
                          titleStyle: TextStyle(
                            color: GlassTokens.of(context).textSub,
                            fontSize: 15,
                          ),
                          children: [
                            Text(
                              '${status == null ? shown.length : shown.where((r) => r['status'] == status).length}',
                              style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                  ];
                  Widget line(List<Widget> items) => IntrinsicHeight(
                    child: Row(
                      spacing: SeekerColors.gap,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final t in items) Expanded(child: t)],
                    ),
                  );
                  // four across squeezes the labels to a few letters on a phone
                  if (!ScreenSize.of(context).isCompact) return line(tiles);
                  return Column(
                    spacing: SeekerColors.gap,
                    children: [
                      line(tiles.sublist(0, 2)),
                      line(tiles.sublist(2)),
                    ],
                  );
                },
              ),
              const SizedBox(height: Gaps.card),
              FathiyahCard(
                title: 'Application History',
                children: [
                  const FathiyahMuted(
                    'View your submitted applications and their current status.',
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(16) / 16;
                      final minWidth = 880 * scale;
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: constraints.maxWidth < minWidth
                              ? minWidth
                              : constraints.maxWidth,
                          child: DataTable(
                            horizontalMargin: 12,
                            columnSpacing: 16,
                            dataRowMinHeight: 0,
                            dataRowMaxHeight: double.infinity,
                            headingRowColor: WidgetStatePropertyAll(
                              GlassTokens.of(context).row,
                            ),
                            columns: [
                              for (final (label, width)
                                  in <(String, TableColumnWidth)>[
                                    ('Job Title', const FlexColumnWidth()),
                                    ('Company', const FlexColumnWidth()),
                                    (
                                      'Date Applied',
                                      FixedColumnWidth(194 * scale),
                                    ),
                                    ('Status', FixedColumnWidth(154 * scale)),
                                    ('Action', const IntrinsicColumnWidth()),
                                  ])
                                DataColumn(
                                  label: Text(label),
                                  columnWidth: width,
                                ),
                            ],
                            rows: [
                              for (final row in rows.cast<Map>())
                                DataRow(
                                  cells: [
                                    DataCell(
                                      fold(row, Text(
                                        '${row['job_title'] ?? 'Job unavailable'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      )),
                                      onTap: busy ? null : () => open(row),
                                    ),
                                    DataCell(
                                      fold(row, Text(
                                        '${row['company_name'] ?? 'Company unavailable'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      )),
                                    ),
                                    DataCell(
                                      fold(row, Text(displayDate(row['applied_at']))),
                                    ),
                                    DataCell(fold(row, applicationStatus(row))),
                                    DataCell(
                                      fold(row, canWithdraw(row)
                                          ? OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor:
                                                    GlassTokens.of(context).danger,
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () => withdraw(row),
                                              child: const Text('Withdraw'),
                                            )
                                          : const FathiyahMuted('None')),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (rows.any((row) => row['status'] == 'rejected')) ...[
                const SizedBox(height: Gaps.card),
                FathiyahCard(
                  title: 'Application Feedback',
                  children: [
                    const FathiyahMuted(
                      'Feedback from employers can help you prepare for future opportunities.',
                    ),
                    for (final row
                        in rows
                            .where((r) => r['status'] == 'rejected')
                            .cast<Map>()) ...[
                      Text(
                        '${row['job_title'] ?? 'Job unavailable'} · ${row['company_name'] ?? 'Company unavailable'}',
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: applicationStatus(row),
                      ),
                      feedback(row),
                    ],
                  ],
                ),
              ],
            ],
            const SizedBox(height: Gaps.card),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AvailableAction(
                  label: 'Previous',
                  onPressed: busy || offset == 0
                      ? null
                      : () {
                          offset -= 20;
                          load();
                        },
                ),
                AvailableAction(
                  label: 'Next',
                  onPressed: busy || rows.length < 20
                      ? null
                      : () {
                          offset += 20;
                          load();
                        },
                ),
              ],
            ),
          ] else ...[
            Text('${selected!['company_name'] ?? 'Company unavailable'}'),
            statusChip(selected!['status']),
            const SizedBox(height: 12),
            FactsCard(
              facts: {
                'Applied': displayDate(selected!['applied_at']),
                if (selected!['interview_at'] != null) ...{
                  'Interview': displayDate(selected!['interview_at']),
                  if (selected!['interview_mode'] != null)
                    'Interview mode': fieldLabel(selected!['interview_mode']),
                  'Interview place': selected!['interview_place'],
                  'Interview link': selected!['interview_link'],
                  'Interview note': selected!['interview_note'],
                },
              },
            ),
            const SizedBox(height: Gaps.card),
            if (canWithdraw(selected!))
              UndoRow(
                gone: pending.contains(selected!['id']),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AvailableAction(
                    label: 'Withdraw application',
                    destructive: true,
                    onPressed: busy ? null : () => withdraw(selected!),
                  ),
                ),
              ),
            if (selected!['status'] == 'rejected') feedback(selected!),
            const SizedBox(height: 24),
            const CardHeader(title: 'Status history'),
            // new key per application and per load, so the line draws again
            StatusTimeline(
              key: ValueKey('${selected!['id']}-${history.length}'),
              history: history.cast<Map>(),
            ),
            const SizedBox(height: 24),
            const CardHeader(title: 'Evidence requests'),
            if (requests.isEmpty) const Text('No evidence requests.'),
            for (final r in requests) ...[
              _RequestCard(
                request: r as Map,
                company: '${selected?['company_name'] ?? 'The recruiter'}',
                onAnswer:
                    busy || r['replied_at'] != null || r['shared_at'] == null
                    ? null
                    : () => reply(r),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    ),
  );
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.company,
    required this.onAnswer,
  });
  final Map request;
  final String company;
  final VoidCallback? onAnswer;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final answered = request['reply'] != null;
    final skill = '${request['skill'] ?? ''}'.trim();
    final small = TextStyle(fontSize: 13, color: t.textSub);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.forum_outlined, size: 18, color: t.link),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Question from $company', style: small),
              ),
              StatusChip(label: answered ? 'Answered' : 'Awaiting answer'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${request['draft']}',
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: t.text,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (skill.isNotEmpty) seekerTag(skill, t.text, t.row),
              Text('Asked ${displayDate(request['shared_at'])}', style: small),
            ],
          ),
          if (answered) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(
                color: t.row,
                borderRadius: BorderRadius.circular(10),
                border: Border(left: BorderSide(color: t.success, width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    request['replied_at'] == null
                        ? 'Your answer'
                        : 'Your answer · ${displayDate(request['replied_at'])}',
                    style: small,
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    '${request['reply']}',
                    style: TextStyle(fontSize: 14, height: 1.5, color: t.text),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: AvailableAction(
                label: 'Answer',
                primary: true,
                onPressed: onAnswer,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EvidenceReplyDialog extends StatefulWidget {
  const _EvidenceReplyDialog({
    required this.request,
    required this.company,
    required this.job,
  });
  final Map request;
  final String company;
  final String job;
  @override
  State<_EvidenceReplyDialog> createState() => _EvidenceReplyState();
}

class _EvidenceReplyState extends State<_EvidenceReplyDialog> {
  final controller = TextEditingController();
  bool consent = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  bool get canSend => consent && controller.text.trim().isNotEmpty;

  Widget asked(GlassTokens t) {
    final request = widget.request;
    final skill = '${request['skill'] ?? ''}'.trim();
    final company = widget.company.trim();
    final job = widget.job.trim();
    final label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: .4,
      color: t.textSub,
    );
    final heading = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: t.text,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What is being asked', style: heading),
        const SizedBox(height: 14),
        if (skill.isNotEmpty) ...[
          Text('Skill asked', style: label),
          const SizedBox(height: 6),
          seekerTag(skill, t.text, t.row),
          const SizedBox(height: 14),
        ],
        Text('Request', style: label),
        const SizedBox(height: 6),
        Text(
          '${request['draft'] ?? ''}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.45,
            color: t.text,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: t.row,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Asked by', style: label),
              const SizedBox(height: 2),
              Text(
                company.isEmpty ? 'The recruiter' : company,
                style: TextStyle(fontSize: 14, color: t.text),
              ),
              if (job.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Job', style: label),
                const SizedBox(height: 2),
                Text(job, style: TextStyle(fontSize: 14, color: t.text)),
              ],
              const SizedBox(height: 10),
              Text('Asked', style: label),
              const SizedBox(height: 2),
              Text(
                displayDate(request['shared_at']),
                style: TextStyle(fontSize: 14, color: t.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget answer(GlassTokens t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Your reply',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: t.text,
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: controller,
        maxLength: 5000,
        minLines: 4,
        maxLines: 8,
        onChanged: (_) => setState(() {}),
        style: TextStyle(fontSize: 14, color: t.text),
        decoration: const InputDecoration(
          labelText: 'Your response',
          alignLabelWithHint: true,
          hintText: 'Say where and how you used it, and what the result was.',
        ),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: t.warningSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.privacy_tip_outlined, size: 16, color: t.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Only share what this job needs. Do not send IC numbers, addresses or bank details.',
                style: TextStyle(fontSize: 13, height: 1.45, color: t.text),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: consent,
              onChanged: (value) => setState(() => consent = value == true),
              activeColor: t.link,
              checkColor: t.inkText,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => consent = !consent),
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'I agree to share this reply with the recruiter for this job.',
                  style: TextStyle(fontSize: 14, height: 1.4, color: t.text),
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final left = asked(t);
    final right = answer(t);
    return AlertDialog(
      title: const ModalTitle('Answer evidence request'),
      scrollable: true,
      content: SizedBox(
        width: 760,
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 10, child: left),
                  const SizedBox(width: 24),
                  Expanded(flex: 13, child: right),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [left, const SizedBox(height: 20), right],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: canSend
              ? () => Navigator.pop(context, controller.text.trim())
              : null,
          child: const Text('Send response'),
        ),
      ],
    );
  }
}
