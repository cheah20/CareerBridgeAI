import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session.dart';
import '../jobs/jobs_api.dart';

final unreadNotificationCountProvider = FutureProvider<int?>((ref) async {
  final session = ref.watch(sessionProvider);
  if (!session.isLoggedIn || session.isPreview || session.role == null) {
    return null;
  }
  final role = session.role == UserRole.jobSeeker
      ? 'seeker'
      : session.role!.apiValue;
  try {
    final rows =
        await ref.watch(jobsApiProvider).call('/$role/notifications') as List;
    return rows.where((row) => row['read_at'] == null).length;
  } catch (_) {
    return null;
  }
});
