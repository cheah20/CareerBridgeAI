part of 'admin_workspace.dart';

extension _AdminReviewList on _AdminWorkspaceState {
  Widget _reviews(Map data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final section in ['companies', 'jobs', 'incidents']) ...[
        Text(switch (section) {
          'companies' => 'Company checks',
          'jobs' => 'Job reviews',
          _ => 'Patrol notices',
        }, style: Theme.of(context).textTheme.headlineSmall),
        if ((data[section] as List? ?? []).isEmpty)
          const JobEmptyState(
            title: 'No records awaiting review.',
            message: 'New records appear here when they are ready for review.',
          ),
        for (final row in data[section] as List? ?? [])
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section == 'incidents') ...[
                  const Text('Standing rule used'),
                  Text('Rule version: ${row['rule_version'] ?? 'Unavailable'}'),
                ] else ...[
                  if (section == 'jobs')
                    Text('${row['job_title'] ?? 'Job unavailable'}'),
                  Text('${row['company_name'] ?? 'Company unavailable'}'),
                  statusChip(row['verification_status'] ?? row['status']),
                ],
                Text(
                  '${section == 'incidents' ? 'Recorded' : 'Submitted'}: ${displayDate(row['created_at'])}',
                ),
                if (section != 'incidents')
                  TextButton(
                    onPressed: () => context.go(
                      '/admin/$section?record=${row['id']}&status=${row['verification_status'] ?? 'pending'}',
                    ),
                    child: Text(
                      section == 'companies' ? 'Review company' : 'Review job',
                    ),
                  ),
              ],
            ),
          ),
      ],
    ],
  );
}
