part of 'recruiter_workspace.dart';

extension _RecruiterCompany on _RecruiterState {
  Future<void> uploadProof() async {
    final selected = companyId;
    if (selected == null) return;
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
    );
    if (file == null || !mounted || companyId != selected) {
      return;
    }
    await act(() async {
      final bytes = await file.xFile.readAsBytes();
      if (!mounted || companyId != selected) return;
      await api.api.uploadProof(
        selected,
        bytes,
        file.name.split('.').last.toLowerCase(),
      );
      if (!mounted || companyId != selected) return;
      uploadedProofCompany = selected;
      uploadedProofName = file.name;
      _showNotice('Proof uploaded for Admin review.');
      await refresh();
    });
  }

  Future<void> editCompany() async {
    final fields = {
      for (final k in [
        'name',
        'registration_no',
        'industry',
        'website',
        'description',
        'location',
      ])
        k: company![k],
    };
    final body = await editRecord(
      context,
      'Company profile',
      fields,
      requiredFields: {'name'},
    );
    if (body == null || !mounted) return;
    await act(() async {
      final row = await call('/company', method: 'PUT', body: body);
      if (mounted) company = row as Map;
    });
  }

  Widget companyInfo() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${company!['name']}',
            style: Theme.of(context).textTheme.displaySmall
                ?.copyWith(fontSize: 30),
          ),
          if (company!['verification_status'] == 'verified')
            Icon(
              Icons.verified,
              size: 22,
              color: GlassTokens.of(context).success,
            ),
          statusChip(company!['verification_status']),
        ],
      ),
      Text(
        [
          company!['industry'],
          company!['location'],
          company!['website'],
        ].where((value) => value != null && '$value'.isNotEmpty).join(' · '),
      ),
    ],
  );

  Widget companyTable() {
    final t = GlassTokens.of(context);
    final rows = {
      'Name': company!['name'],
      'Industry': company!['industry'],
      'Location': company!['location'],
      'Website': company!['website'],
      'Registration number': company!['registration_no'],
    };
    return Column(
      children: [
        for (final e in rows.entries)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.cardEdge)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 170,
                  child: Text(e.key, style: TextStyle(color: t.textSub)),
                ),
                Expanded(
                  child: Text(
                    '${e.value ?? ''}'.trim().isEmpty ? '-' : '${e.value}',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget companyProfile() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GlassCard(
        radius: 20,
        padding: EdgeInsets.all(ScreenSize.of(context).isCompact ? 16 : 28),
        child: Row(
          children: [
            InitialsAvatar(name: '${company!['name']}', size: 80, tile: true),
            SizedBox(width: ScreenSize.of(context).isCompact ? 16 : 20),
            Expanded(child: companyInfo()),
          ],
        ),
      ),
      const SizedBox(height: Gaps.card),
      Align(
        alignment: Alignment.centerLeft,
        child: PillTabs<bool>(
          tabs: const {false: 'Overview', true: 'Edit'},
          value: companyEditTab,
          onChanged: setCompanyEdit,
        ),
      ),
      const SizedBox(height: Gaps.card),
      TwoPane(
        main: GlassCard(
          child: companyEditTab
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'Edit company'),
                    const Text(
                      'Change the name, industry, website, location, registration number and description.',
                    ),
                    const SizedBox(height: Gaps.card),
                    button('Edit company', editCompany, primary: true),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardHeader(title: 'About'),
                    Text('${company!['description'] ?? ''}'),
                    const SizedBox(height: Gaps.card),
                    companyTable(),
                  ],
                ),
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CardHeader(title: 'Proof of registration'),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(
                      uploadedProofCompany == companyId &&
                              uploadedProofName != null
                          ? uploadedProofName!
                          : '${company!['proof_file_name'] ?? 'Registration document'}',
                    ),
                  ),
                  if (company!['rejection_reason'] != null)
                    Text('${company!['rejection_reason']}'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: button('Replace proof', uploadProof),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'One PDF, PNG or JPEG up to 5 MB. A new upload replaces the previous proof.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gaps.card),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CardHeader(title: 'Evidence reports'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: autoReports?['enabled'] == true,
                    onChanged: busy || autoReports == null
                        ? null
                        : setAutoReports,
                    title: const Text(
                      'Prepare evidence reports when applications arrive',
                    ),
                    subtitle: Text(
                      autoReports?['enabled'] == true &&
                              autoReports?['by_me'] != true
                          ? 'Turned on by another member of your company.'
                          : 'Rules only, every application, in arrival order. Nothing is sent to candidates.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
