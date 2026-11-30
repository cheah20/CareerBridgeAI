part of 'admin_workspace.dart';

final _reviewNameStyle = TextButton.styleFrom(
  padding: EdgeInsets.zero,
  alignment: Alignment.centerLeft,
  textStyle: const TextStyle(
    fontFamily: appFont,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  ),
);

extension _AdminReviewQueue on _AdminWorkspaceState {
  Future<void> _review(
    Map row,
    String label,
    String path,
    Map<String, dynamic> body,
  ) async {
    if (widget.page == 'jobs' && row['draft_version'] != null) {
      body['expected_version'] = row['draft_version'];
    }
    if (widget.page == 'companies' && body['decision'] == 'verified') {
      final confirmed = await _confirmNote(
        title: 'Confirm company approval',
        content: Text(
          '${row['name']} will be marked Verified. Recruiters can submit job postings for review.',
        ),
        minimum: 0,
        fieldLabel: 'Review note',
        confirmation: 'I have verified the registration number and supporting proof documents.',
      );
      if (confirmed == null || !mounted) return;
      await _write(path, 'POST', body);
      return;
    }
    if (widget.page == 'jobs' && body['decision'] == 'published') {
      final needsNote =
          row['company_verified'] != true ||
          (row['check_findings'] as List? ?? []).isNotEmpty;
      final note = await _confirmNote(
        title: '$label?',
        content: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: needsNote ? StatusPalette.warningBackground : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            needsNote
                ? "${row['title']} needs a review note because the company is unverified or the check returned findings."
                : "Publish ${row['title']}?",
          ),
        ),
        minimum: needsNote ? 10 : 0,
        fieldLabel: 'Review note',
        confirmation: 'I have reviewed the job description and check findings and approve publishing this listing.',
      );
      if (note == null || !mounted) return;
      if (note.isNotEmpty) body['note'] = note;
      await _write(path, 'POST', body);
      return;
    }
    if (body['decision'] == 'rejected') {
      var reason = '';
      final company = widget.page == 'companies';
      final categories = company
          ? [
              'Invalid or expired SSM certificate',
              'Submitted profile does not match uploaded PDF',
              'Incomplete or unreadable supporting PDF document',
              'Unverifiable business address or personal email domain',
              'Suspected shell or fraudulent company',
            ]
          : ['Job description', 'Requirements', 'Posting details', 'Other'];
      String? category = company ? categories.first : null;
      final form = GlobalKey<FormState>();
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('What needs to change?'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: category,
                  items: [
                    for (final value in categories)
                      DropdownMenuItem(value: value, child: Text(value)),
                  ],
                  onChanged: (value) => category = value,
                  validator: (value) =>
                      value == null ? 'Choose a category.' : null,
                  decoration: const InputDecoration(
                    labelText: 'Reason category',
                  ),
                ),
                TextFormField(
                  onChanged: (value) => reason = value.trim(),
                  validator: (value) =>
                      (value ?? '').trim().characters.length < 10
                      ? 'Enter at least 10 characters so the recruiter knows what to change.'
                      : null,
                  maxLength: widget.page == 'companies' ? 2900 : 3000,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(context, true);
              },
              child: const Text('Confirm Reject'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      if (company) {
        body['reason'] = '$category: $reason';
      } else {
        body['category'] = category;
        body['note'] = reason;
      }
      await _write(path, 'POST', body);
    }
  }

  Widget _queue(List data) {
    final companies = widget.page == 'companies';
    int findings(Map row) => (row['check_findings'] as List? ?? []).length;
    bool waiting(Map row) => companies
        ? ['pending', 're_review'].contains(row['verification_status'])
        : row['status'] == 'pending_review';
    final cards = companies
        ? <String, (String, String)>{
            'all': ('All submissions', '${data.length}'),
            'pending': (
              'Waiting review',
              '${data.where((r) => waiting(r)).length}',
            ),
            'verified': (
              'Approved',
              '${data.where((r) => r['verification_status'] == 'verified').length}',
            ),
            'rejected': (
              'Rejected',
              '${data.where((r) => r['verification_status'] == 'rejected').length}',
            ),
          }
        : <String, (String, String)>{
            'all': ('All job posts', '${data.length}'),
            'pending': (
              'Waiting review',
              '${data.where((r) => waiting(r)).length}',
            ),
            'findings': (
              'Has check findings',
              '${data.where((r) => findings(r) > 0).length}',
            ),
          };
    final query = _search.trim().toLowerCase();
    final rows = data.where((r) {
      final matches =
          _companyStatus == 'all' ||
          (_companyStatus == 'pending' && waiting(r)) ||
          (companies && r['verification_status'] == _companyStatus) ||
          (!companies && _companyStatus == 'findings' && findings(r) > 0);
      return (widget.recordId == null || r['id'] == widget.recordId) &&
          matches &&
          (companies ||
              _findingsFilter == 'all' ||
              (_findingsFilter == 'has') == (findings(r) > 0)) &&
          '${r[companies ? 'name' : 'title'] ?? ''} ${r[companies ? 'registration_no' : 'company_name'] ?? ''}'
              .toLowerCase()
              .contains(query);
    }).toList();
    if (!companies && _sortFindings) {
      final arrival = {for (var i = 0; i < data.length; i++) data[i]['id']: i};
      rows.sort((a, b) {
        final count = findings(b).compareTo(findings(a));
        return count != 0
            ? count
            : arrival[a['id']]!.compareTo(arrival[b['id']]!);
      });
    }
    final contact = companies && data.any((r) => r['contact_person'] != null);
    Widget text(dynamic value) => Text('${value ?? 'Not recorded'}');
    Widget mono(dynamic value) => Chip(
      label: Text(
        '${value ?? 'Not recorded'}',
        softWrap: false,
        style: const TextStyle(fontSize: 13),
      ),
    );
    Widget decisions(Map row) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (companies)
          OutlinedButton(
            onPressed: _busy ? null : () => _proof(row),
            child: Text(waiting(row) ? 'Review' : 'View'),
          ),
        if (waiting(row))
          for (final approve in [true, false])
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: approve
                    ? StatusPalette.successText
                    : Theme.of(context).colorScheme.error,
                side: BorderSide(
                  color: approve
                      ? StatusPalette.successText
                      : Theme.of(context).colorScheme.error,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _busy
                  ? null
                  : () => _review(
                      row,
                      approve ? 'Approve' : 'Reject',
                      '/admin/${widget.page}/${row['id']}/review',
                      {
                        'decision': approve
                            ? (companies ? 'verified' : 'published')
                            : 'rejected',
                      },
                    ),
              child: Text(approve ? 'Approve' : 'Reject'),
            ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpis(cards),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            companies
                                ? 'Verification queue'
                                : 'Job review queue',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Chip(
                            label: Text(
                              'Displaying: ${cards[_companyStatus]?.$1 ?? 'All'} (${rows.length})',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    if (!companies)
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<String>(
                          initialValue: _findingsFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Check findings',
                          ),
                          items: const [
                            DropdownMenuItem(value: 'all', child: Text('All')),
                            DropdownMenuItem(
                              value: 'has',
                              child: Text('Has findings'),
                            ),
                            DropdownMenuItem(
                              value: 'none',
                              child: Text('No findings'),
                            ),
                          ],
                          onChanged: _filterFindings,
                        ),
                      ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        key: ValueKey(widget.page),
                        decoration: InputDecoration(
                          labelText: companies
                              ? 'Search company or registration number'
                              : 'Search title or company',
                        ),
                        onChanged: _searchRecords,
                      ),
                    ),
                  ],
                ),
                if (!companies) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Prepared automatically · Zero findings means no implemented check triggered.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: StatusPalette.mutedText),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: true,
                          label: Text('Sort by check findings'),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text('Reset to arrival order'),
                        ),
                      ],
                      selected: {_sortFindings},
                      onSelectionChanged: (value) =>
                          _sortByFindings(value.single),
                    ),
                  ),
                ],
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No records match the selected filter or search.',
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth < 900
                          ? 900.0
                          : constraints.maxWidth;
                      final headings = [
                        companies ? 'Company profile' : 'Job title',
                        companies ? 'Registration number' : 'Location',
                        if (contact) 'Contact person',
                        companies ? 'Proof documents' : 'Check findings',
                        if (companies) 'Submitted',
                        'Status',
                        'Actions',
                      ];
                      final fractions = companies
                          ? (contact
                                ? [0.13, 0.17, 0.10, 0.10, 0.19, 0.10, 0.21]
                                : [0.19, 0.17, 0.13, 0.19, 0.11, 0.21])
                          : [0.25, 0.13, 0.28, 0.12, 0.22];
                      final usable = width - 20 - 12 * (headings.length - 1);
                      Widget cell(int index, Widget child) => SizedBox(
                        width: usable * fractions[index],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: child,
                        ),
                      );
                      return Scrollbar(
                        controller: _queueScroll,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _queueScroll,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(bottom: 14),
                          child: SizedBox(
                            width: width,
                            child: DataTable(
                              horizontalMargin: 10,
                              columnSpacing: 12,
                              dataRowMinHeight: 90,
                              dataRowMaxHeight: double.infinity,
                              columns: [
                                for (final (i, heading) in headings.indexed)
                                  DataColumn(label: cell(i, Text(heading))),
                              ],
                              rows: [
                                for (final row in _pageRows(rows))
                                  DataRow(
                                    cells: [
                                      DataCell(
                                        cell(
                                          0,
                                          companies
                                              ? _companyName(row)
                                              : _jobName(row),
                                        ),
                                      ),
                                      DataCell(
                                        cell(
                                          1,
                                          companies
                                              ? FittedBox(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  fit: BoxFit.scaleDown,
                                                  child: mono(
                                                    row['registration_no'],
                                                  ),
                                                )
                                              : text(row['location']),
                                        ),
                                      ),
                                      if (contact)
                                        DataCell(
                                          cell(2, text(row['contact_person'])),
                                        ),
                                      DataCell(
                                        cell(
                                          contact ? 3 : 2,
                                          companies
                                              ? Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: ActionChip(
                                                    label: Text(
                                                      '${row['proof_file_name'] ?? 'View proof'}',
                                                    ),
                                                    onPressed: _busy
                                                        ? null
                                                        : () => _proof(row),
                                                  ),
                                                )
                                              : Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (findings(row) == 0)
                                                      const Text('No findings'),
                                                    for (final finding
                                                        in row['check_findings']
                                                                as List? ??
                                                            []) ...[
                                                      Tooltip(
                                                        message:
                                                            '${finding['text']}\n${finding['why']}',
                                                        child: Text(
                                                          '• ${finding['text']}',
                                                        ),
                                                      ),
                                                      if (finding['field'] !=
                                                              null ||
                                                          finding['level'] !=
                                                              null)
                                                        Chip(
                                                          label: Text(
                                                            fieldLabel(
                                                              '${finding['field'] ?? finding['level']}',
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ],
                                                ),
                                        ),
                                      ),
                                      if (companies)
                                        DataCell(
                                          cell(
                                            contact ? 4 : 3,
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                displayDate(
                                                  row['submitted_at'] ??
                                                      row['created_at'],
                                                ),
                                                softWrap: false,
                                              ),
                                            ),
                                          ),
                                        ),
                                      DataCell(
                                        cell(
                                          headings.length - 2,
                                          statusChip(
                                            row[companies
                                                ? 'verification_status'
                                                : 'status'],
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        cell(
                                          headings.length - 1,
                                          decisions(row),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                _pagination(rows.length, companies ? 'company' : 'job'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
