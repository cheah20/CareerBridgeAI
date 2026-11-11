import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'jobs_api.dart';
import 'job_widgets.dart';

class JobBrowsePage extends ConsumerStatefulWidget {
  const JobBrowsePage({super.key, this.public = false});
  final bool public;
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
    Future.microtask(load);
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
          title: Text('${job['title']}'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  recordText(job, [
                    'description',
                    'location',
                    'work_mode',
                    'work_type',
                    'experience_level',
                    'required_skills',
                    'application_deadline',
                  ]),
                  if (!widget.public && row['coverage'] != null)
                    Text('Skill coverage: ${row['coverage']}'),
                  if (!widget.public) ...[
                    if (resumes.isEmpty)
                      const Text('Upload a completed resume before applying.'),
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Choose a resume',
                      ),
                      items: [
                        for (final r in resumes.where(
                          (r) => r['file_removed'] != true,
                        ))
                          DropdownMenuItem(
                            value: '${r['id']}',
                            child: Text('${r['file_name'] ?? r['id']}'),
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

  @override
  Widget build(BuildContext context) => JobDataView(
    loading: busy,
    error: error,
    retry: load,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.public ? 'Browse jobs' : 'Job matches',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (!widget.public)
          SwitchListTile(
            title: const Text('Recommended from your profile'),
            value: recommended,
            onChanged: busy
                ? null
                : (v) {
                    setState(() {
                      recommended = v;
                      offset = 0;
                    });
                    load();
                  },
          ),
        if (!recommended) ...[
          TextField(
            controller: search,
            decoration: const InputDecoration(labelText: 'Search job titles'),
          ),
          TextField(
            controller: location,
            decoration: const InputDecoration(labelText: 'Location'),
          ),
          DropdownButtonFormField<String>(
            initialValue: mode,
            decoration: const InputDecoration(labelText: 'Work mode'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All modes')),
              for (final v in ['on_site', 'remote', 'hybrid'])
                DropdownMenuItem(value: v, child: Text(words(v))),
            ],
            onChanged: (v) => setState(() => mode = v),
          ),
          DropdownButtonFormField<String>(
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
                DropdownMenuItem(value: v, child: Text(words(v))),
            ],
            onChanged: (v) => setState(() => type = v),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () {
                    offset = 0;
                    load();
                  },
            child: const Text('Search'),
          ),
        ],
        if (!busy && error == null && jobs.isEmpty)
          const Text('No published jobs found.'),
        for (final job in jobs)
          ListTile(
            title: Text('${job['title']}'),
            subtitle: Text(
              '${job['location'] ?? ''} · ${words(job['work_mode'])}',
            ),
            trailing: const Text('View job'),
            onTap: busy ? null : () => detail(job as Map),
          ),
        Row(
          children: [
            TextButton(
              onPressed: busy || offset == 0
                  ? null
                  : () {
                      offset -= 20;
                      load();
                    },
              child: const Text('Previous'),
            ),
            TextButton(
              onPressed: busy || jobs.length < 20
                  ? null
                  : () {
                      offset += 20;
                      load();
                    },
              child: const Text('Next'),
            ),
          ],
        ),
      ],
    ),
  );
}
