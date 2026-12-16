import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../auth/session.dart';
import 'brain_access.dart';

// reached by a typed link or in preview; the sidebar opens the site straight away
class BrainPage extends ConsumerWidget {
  const BrainPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (!canViewBrain(session)) {
      return const Text('You do not have access to this page.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PageHeader(
          kicker: 'Admin',
          title: 'System brain',
          subtitle: 'The live map of what the system did opens as its own site. Sign in there with a super admin account; preview mode has no sign-in for it.',
        ),
        FilledButton.icon(
          onPressed: session.isPreview ? null : () => openBrain(context),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Open System brain'),
        ),
      ],
    );
  }
}
