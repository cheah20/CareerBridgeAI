part of 'admin_workspace.dart';

extension _AdminJobReview on _AdminWorkspaceState {
  Future<void> _jobDetails(Map row) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: PageHeader(
        kicker: '${row['company_name'] ?? 'Job review'}',
        title: '${row['title']}',
        subtitle: 'Review the posting and the check findings before deciding.',
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: statusChip(row['status']),
              ),
              if ('${row['description'] ?? ''}'.trim().isNotEmpty)
                SelectableText('${row['description']}'),
              FactsCard(
                facts: {
                  'Record reference': row['id'],
                  'Location': row['location'],
                  'Work mode': fieldLabel(row['work_mode']),
                  'Work type': fieldLabel(row['work_type']),
                  'Required skills': (row['required_skills'] as List?)?.join(
                    ', ',
                  ),
                  'Closing date': row['application_deadline'] == null
                      ? null
                      : displayDate(row['application_deadline']),
                },
              ),
              const CardHeader(title: 'Check findings'),
              if ((row['check_findings'] as List? ?? []).isEmpty)
                const Text('The check returned no findings.'),
              for (final finding in row['check_findings'] as List? ?? [])
                ListTile(
                  title: Text('${finding['text']}'),
                  subtitle: Text('${finding['why']}'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Widget _jobName(Map row) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        style: _reviewNameStyle,
        onPressed: () => _jobDetails(row),
        child: Text(_text(row['title'])),
      ),
      Text(_text(row['company_name'])),
      if (row['company_verified'] != true)
        const StatusChip(label: 'Unverified company'),
    ],
  );
}
