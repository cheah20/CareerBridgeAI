part of 'admin_workspace.dart';

extension _AdminReviewList on _AdminWorkspaceState {
  Widget _reviews(Map data) {
    final superAdmin = ref.read(sessionProvider).isSuperAdmin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gaps.card,
      children: [
        for (final (section, title) in [
          ('companies', 'Company checks'),
          ('jobs', 'Job reviews'),
          if (superAdmin) ('incidents', 'Patrol notices'),
        ]) ...[
          Text(title, style: Theme.of(context).textTheme.sectionHeading),
          if ((data[section] as List? ?? []).isEmpty)
            JobEmptyState(
              title: 'No records awaiting review.',
              message: section == 'incidents'
                  ? 'Check Alerts & API usage for the latest patrol result.'
                  : 'Refresh to check whether new records are ready for review.',
            )
          else if (section == 'incidents')
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  for (final row in data[section])
                    KeyFactsGrid(
                      facts: {
                        'Notice': 'Standing rule used',
                        'Rule version': row['rule_version'] ?? 'Unavailable',
                        'Recorded': displayDate(row['created_at']),
                      },
                    ),
                ],
              ),
            )
          else
            _reviewTable(section, (data[section] as List).cast<Map>()),
        ],
      ],
    );
  }

  Widget _reviewTable(String section, List<Map> records) {
    final companies = section == 'companies';
    return _recordTable(
      [if (!companies) 'Job', 'Company', 'Status', 'Submitted', 'Action'],
      [
        for (final (i, row) in records.indexed)
          DataRow(
            cells: [
              for (final cell in [
                if (!companies)
                  _reviewName(row['job_title'] ?? 'Job unavailable'),
                _reviewName(row['company_name'] ?? 'Company unavailable'),
                DataCell(
                  statusChip(row['verification_status'] ?? row['status']),
                ),
                _dateCell(row['created_at']),
                DataCell(
                  _rowAction(
                    companies ? 'Review company' : 'Review job',
                    () => context.go(
                      '/admin/$section?record=${row['id']}&status=${row['verification_status'] ?? 'pending'}',
                    ),
                  ),
                ),
              ])
                DataCell(FadeSlideIn(index: i, child: cell.child)),
            ],
          ),
      ],
    );
  }

  DataCell _reviewName(Object name) => DataCell(
    ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: Text('$name'),
    ),
  );
}
