import 'package:flutter/material.dart';

import '../jobs/fiqz_parts.dart';
import '../jobs/job_browse_page.dart';
import '../jobs/job_detail_page.dart';
import 'public_frame.dart';

class PublicJobsPage extends StatelessWidget {
  const PublicJobsPage({super.key, this.jobId});
  final String? jobId;

  @override
  Widget build(BuildContext context) => PublicFrame(
    child: FiqzFrame(
      child: jobId == null
          ? const JobBrowsePage(public: true)
          : JobDetailPage(key: ValueKey(jobId), jobId: jobId!, public: true),
    ),
  );
}
