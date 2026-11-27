import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../jobs/jobs_api.dart';

class JobHelperSettings extends ConsumerStatefulWidget {
  const JobHelperSettings({super.key});

  @override
  ConsumerState<JobHelperSettings> createState() => _JobHelperSettingsState();
}

class _JobHelperSettingsState extends ConsumerState<JobHelperSettings> {
  Map<String, dynamic>? _settings;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final result = await ref.read(jobsApiProvider).call('/seeker/job-helper');
      if (mounted) {
        setState(() {
          _settings = Map<String, dynamic>.from(result as Map);
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Your settings could not be loaded. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(String key, bool value) async {
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(jobsApiProvider)
          .call(
            '/seeker/job-helper',
            method: 'PUT',
            body: {..._settings!, key: value},
          );
      if (mounted) {
        setState(() {
          _settings = Map<String, dynamic>.from(result as Map);
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Your change could not be saved. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CardHeader(title: 'Job helper preferences'),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (_settings == null && !_busy)
          OutlinedButton(
            onPressed: _load,
            child: const Text('Retry helper settings'),
          ),
        if (_settings != null)
          for (final option in const [
            (
              'job_helper',
              'Job helper',
              'Get job suggestions, a daily digest in the app and coach check-ins; you decide what to do next.',
            ),
            (
              'helper_drafts',
              'Prepare application drafts for the best matches',
              'Let the helper prepare drafts for you to review when you choose.',
            ),
            (
              'digest_email',
              'Email me the daily digest',
              'Choose to receive your daily digest by email while Job helper is on.',
            ),
          ])
            OwnerFocusRing(
              child: SwitchListTile(
                key: ValueKey(option.$1),
                title: Text(option.$2),
                subtitle: Text(
                  option.$1 == 'digest_email' &&
                          _settings?['job_helper'] != true
                      ? 'Turn on Job helper to use this.'
                      : option.$3,
                ),
                value: _settings?[option.$1] == true,
                onChanged:
                    _busy ||
                        (option.$1 == 'digest_email' &&
                            _settings?['job_helper'] != true)
                    ? null
                    : (value) => _save(option.$1, value),
              ),
            ),
      ],
    ),
  );
}
