import 'package:flutter/material.dart';

import '../../core/widgets/glass.dart';

import '../../core/widgets/redesign_parts.dart';

import '../../core/widgets/page_parts.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'jobs_api.dart';
import 'job_widgets.dart';

class JobBrowsePage extends ConsumerStatefulWidget {
  const JobBrowsePage({super.key, this.public = false, this.jobId});
  final bool public;
  final String? jobId;
  @override
  ConsumerState<JobBrowsePage> createState() => _JobBrowseState();
}

class _JobBrowseState extends ConsumerState<JobBrowsePage> {
  final search = TextEditingController();
  final location = TextEditingController();
  List<dynamic> jobs = [];
  bool busy = true;
  bool recommended = false;
  String? error;
  String? mode;
  String? type;
  int offset = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await load();
      if (mounted && widget.jobId != null) await detail({'id': widget.jobId});
    });
  }

  @override
  void dispose() {
    search.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      jobs = [];
    });
    try {
      final path = recommended ? '/seeker/jobs/recommended' : '/jobs';
      final uri = Uri(
        path: path,
        queryParameters: {
          'offset': '$offset',
          if (!recommended && search.text.trim().isNotEmpty)
            'search': search.text.trim(),
          if (!recommended && location.text.trim().isNotEmpty)
            'location': location.text.trim(),
          if (!recommended && mode != null) 'work_mode': mode!,
          if (!recommended && type != null) 'work_type': type!,
        },
      );
      final rows = await ref.read(jobsApiProvider).call(uri.toString()) as List;
      if (mounted) setState(() => jobs = rows);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Jobs are unavailable. Please try again.');
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> detail(Map row) async {
    Map job;
    List resumes = [];
    setState(() {
      busy = true;
      error = null;
    });
    try {
      job = await ref.read(jobsApiProvider).call('/jobs/${row['id']}') as Map;
      if (!widget.public) {
        resumes =
            (await ref.read(jobsApiProvider).call('/seeker/resumes') as List)
                .where(
                  (r) =>
                      r['upload_state'] == null ||
                      r['upload_state'] == 'completed',
                )
                .toList();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Job details are unavailable. Please try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => busy = false);
    String? selected;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: PageHeader(
            kicker: job['company_name'] as String? ?? 'Job details',
            title: '${job['title']}',
            subtitle: 'Review the role and requirements before applying.',
          ),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if ('${job['description'] ?? ''}'.trim().isNotEmpty)
                    SelectableText('${job['description']}'),
                  FactsCard(
                    facts: {
                      'Location': job['location'],
                      'Work mode': job['work_mode'] == null
                          ? null
                          : fieldLabel(job['work_mode'] as String),
                      'Work type': job['work_type'] == null
                          ? null
                          : fieldLabel(job['work_type'] as String),
                      'Experience': job['experience_level'] == null
                          ? null
                          : fieldLabel(job['experience_level'] as String),
                      'Required skills': (job['required_skills'] as List?)
                          ?.join(', '),
                      'Closing date': job['application_deadline'] == null
                          ? null
                          : displayDate(job['application_deadline']),
                    },
                  ),
                  if (!widget.public && row['coverage'] != null)
                    Text('Skill coverage: ${row['coverage']}'),
                  if (!widget.public) ...[
                    if (resumes.isEmpty)
                      const Text('Upload a completed resume before applying.'),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Choose a resume',
                      ),
                      items: [
                        for (final r in resumes.where(
                          (r) => r['file_removed'] != true,
                        ))
                          DropdownMenuItem(
                            value: '${r['id']}',
                            child: Text('${r['file_name'] ?? 'Saved resume'}'),
                          ),
                      ],
                      onChanged: (v) => update(() => selected = v),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Close'),
            ),
            if (!widget.public)
              FilledButton(
                onPressed: selected == null || job['status'] != 'published'
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Apply with this resume'),
              ),
            if (widget.public)
              FilledButton(
                onPressed: () {
                  Navigator.pop(context, false);
                  this.context.go('/login?from=/seeker/jobs');
                },
                child: const Text('Log in to apply'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || apply != true) return;
    if (!await confirmJobAction(
      context,
      'Submit application?',
      'Send your chosen resume for ${job['title']}?',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await ref
          .read(jobsApiProvider)
          .call(
            '/seeker/applications',
            method: 'POST',
            body: {'job_id': job['id'], 'resume_id': selected},
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Application submitted.')));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Your application could not be submitted. Please try again.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  List<Widget> _fields() => [
    TextField(
      controller: search,
      decoration: const InputDecoration(labelText: 'Search job titles'),
    ),
    TextField(
      controller: location,
      decoration: const InputDecoration(labelText: 'Location'),
    ),
    DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: mode,
      decoration: const InputDecoration(labelText: 'Work mode'),
      items: [
        const DropdownMenuItem(value: null, child: Text('All modes')),
        for (final v in ['on_site', 'remote', 'hybrid'])
          DropdownMenuItem(value: v, child: Text(fieldLabel(v))),
      ],
      onChanged: (v) => setState(() => mode = v),
    ),
    DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: type,
      decoration: const InputDecoration(labelText: 'Work type'),
      items: [
        const DropdownMenuItem(value: null, child: Text('All types')),
        for (final v in [
          'full_time',
          'part_time',
          'contract',
          'internship',
          'temporary',
        ])
          DropdownMenuItem(value: v, child: Text(fieldLabel(v))),
      ],
      onChanged: (v) => setState(() => type = v),
    ),
  ];

  Widget _searchButton() => FilledButton(
    onPressed: busy
        ? null
        : () {
            offset = 0;
            load();
          },
    child: const Text('Search'),
  );

  @override
  Widget build(BuildContext context) => JobDataView(
    loading: busy,
    error: error,
    retry: load,
    header: widget.public
        ? Text('Browse jobs', style: Theme.of(context).textTheme.headlineMedium)
        : PageHeader(
            kicker: 'Job seeker',
            title: 'Job matches',
            subtitle: 'Explore published roles and open a job to review its requirements.',
          ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.public)
                SwitchListTile(
                  title: const Text('Recommended from your profile'),
                  value: recommended,
                  onChanged: busy
                      ? null
                      : (value) {
                          setState(() {
                            recommended = value;
                            offset = 0;
                          });
                          load();
                        },
                ),
              if (!recommended)
                LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final field in _fields())
                        SizedBox(
                          width: (constraints.maxWidth - 48) / 5,
                          child: field,
                        ),
                      _searchButton(),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!busy && error == null && jobs.isEmpty)
          const JobEmptyState(
            title: 'No published jobs found.',
            message: 'Try changing your search or work preferences.',
          ),
        for (final job in jobs)
          if (widget.public)
            ListTile(
              title: Text('${job['title']}'),
              subtitle: Text(
                '${job['location'] ?? ''} · ${fieldLabel(job['work_mode'])}',
              ),
              trailing: OutlinedButton(
                onPressed: busy ? null : () => detail(job as Map),
                child: const Text('View job'),
              ),
              onTap: busy ? null : () => detail(job as Map),
            )
          else
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                title: Text('${job['title']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KeyFactsGrid(
                      facts: {
                        'Company': job['company_name'],
                        'Location': job['location'],
                        'Work mode': fieldLabel('${job['work_mode'] ?? ''}'),
                        'Work type': fieldLabel('${job['work_type'] ?? ''}'),
                      },
                    ),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final skill
                            in job['required_skills'] as List? ?? [])
                          Chip(label: Text('$skill')),
                      ],
                    ),
                  ],
                ),
                trailing: OutlinedButton(
                  onPressed: busy ? null : () => detail(job as Map),
                  child: const Text('View job'),
                ),
                onTap: busy ? null : () => detail(job as Map),
              ),
            ),
        Row(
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
              onPressed: busy || jobs.length < 20
                  ? null
                  : () {
                      offset += 20;
                      load();
                    },
            ),
          ],
        ),
      ],
    ),
  );
}
