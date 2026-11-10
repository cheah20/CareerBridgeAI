import 'package:flutter/material.dart';

import '../jobs/job_browse_page.dart';
import 'public_frame.dart';

class PublicJobsPage extends StatelessWidget {
  const PublicJobsPage({super.key});
  @override
  Widget build(BuildContext context) =>
      const PublicFrame(child: JobBrowsePage(public: true));
}
