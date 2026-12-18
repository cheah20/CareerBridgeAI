part of 'admin_workspace.dart';

extension _AdminCompanyVerification on _AdminWorkspaceState {
  Future<void> _proof(Map row) async {
    _setBusy(true, clearError: true);
    try {
      final response = await ref
          .read(jobsApiProvider)
          .api
          .send('/admin/companies/${row['id']}/proof', absolute: true);
      if (!mounted) return;
      _setBusy(false);
      final mime = response.headers['content-type']!.split(';').first;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const ModalTitle('Company profile and proof'),
          content: SizedBox(
            width: 1000,
            height: 600,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CardHeader(title: 'Submitted company details'),
                        FactsCard(
                          facts: {
                            'Company': row['name'],
                            'Registration number': row['registration_no'],
                            'Industry': row['industry'],
                            'Location': row['location'],
                            'Contact person': row['contact_person'],
                            'Reference': row['id'],
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  flex: 2,
                  child: mime.startsWith('image/')
                      ? Image.memory(response.bodyBytes)
                      : ResumeViewer(bytes: response.bodyBytes, mime: mime),
                ),
              ],
            ),
          ),
          actions: [
            if (['pending', 're_review'].contains(row['verification_status']))
              for (final approve in [true, false])
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _review(
                      row,
                      approve ? 'Approve' : 'Reject',
                      '/admin/companies/${row['id']}/review',
                      {'decision': approve ? 'verified' : 'rejected'},
                    );
                  },
                  child: Text(approve ? 'Approve' : 'Reject'),
                ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (_) {
      _showError('Proof is unavailable. Please refresh and try again.');
    }
    _setBusy(false);
  }

  Widget _companyName(Map row) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        style: _reviewNameStyle,
        onPressed: _busy ? null : () => _proof(row),
        child: Text(_text(row['name'])),
      ),
      for (final field in ['industry', 'location'])
        if ('${row[field] ?? ''}'.trim().isNotEmpty) Text('${row[field]}'),
      if (row['verification_status'] == 'rejected' &&
          row['rejection_reason'] != null)
        Container(
          padding: const EdgeInsets.all(8),
          color: Theme.of(context).colorScheme.errorContainer,
          child: Text('Rejection reason: ${row['rejection_reason']}'),
        ),
    ],
  );
}
