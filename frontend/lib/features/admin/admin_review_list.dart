part of 'admin_workspace.dart';

extension _AdminReviewList on _AdminWorkspaceState {
  Widget _reviews(Map data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final section in ['companies', 'jobs', 'incidents']) ...[
        const SizedBox(height: 32),
        Text(switch (section) {
          'companies' => 'Company checks',
          'jobs' => 'Job reviews',
          _ => 'Patrol notices',
        }, style: Theme.of(context).textTheme.sectionHeading),
        const SizedBox(height: 12),
        if ((data[section] as List? ?? []).isEmpty)
          const JobEmptyState(
            title: 'No records awaiting review.',
            message: 'New records appear here when they are ready for review.',
          ),
        for (final (index, row) in (data[section] as List? ?? []).indexed) ...[
          if (index > 0) const SizedBox(height: Gaps.card),
          _recordCard(
            title: switch (section) {
              'incidents' => 'Standing rule used',
              'jobs' => '${row['job_title'] ?? 'Job unavailable'}',
              _ => '${row['company_name'] ?? 'Company unavailable'}',
            },
            status: section == 'incidents'
                ? null
                : statusChip(row['verification_status'] ?? row['status']),
            facts: {
              if (section == 'jobs')
                'Company': row['company_name'] ?? 'Company unavailable',
              if (section == 'incidents')
                'Rule version': row['rule_version'] ?? 'Unavailable',
              section == 'incidents' ? 'Recorded' : 'Submitted': displayDate(
                row['created_at'],
              ),
            },
            actions: [
              if (section != 'incidents')
                FilledButton(
                  onPressed: () => context.go(
                    '/admin/$section?record=${row['id']}&status=${row['verification_status'] ?? 'pending'}',
                  ),
                  child: Text(
                    section == 'companies' ? 'Review company' : 'Review job',
                  ),
                ),
            ],
          ),
        ],
      ],
    ],
  );
}
