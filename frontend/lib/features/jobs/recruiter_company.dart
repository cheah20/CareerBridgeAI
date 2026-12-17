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

  Widget companyProfile() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GlassCard(
        radius: 20,
        padding: EdgeInsets.all(ScreenSize.of(context).isCompact ? 16 : 28),
        child: ScreenSize.of(context).isCompact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      InitialsAvatar(
                        name: '${company!['name']}',
                        size: 80,
                        tile: true,
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: companyInfo()),
                    ],
                  ),
                  const SizedBox(height: 16),
                  button('Edit company', editCompany, primary: true),
                ],
              )
            : Row(
                children: [
                  InitialsAvatar(
                    name: '${company!['name']}',
                    size: 80,
                    tile: true,
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: companyInfo()),
                  button('Edit company', editCompany, primary: true),
                ],
              ),
      ),
      const SizedBox(height: 24),
      TwoPane(
        main: GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHeader(title: 'About'),
              Text('${company!['description'] ?? ''}'),
              const SizedBox(height: Gaps.card),
              KeyFactsGrid(
                facts: {
                  'Industry': company!['industry'],
                  'Location': company!['location'],
                  'Registration': company!['registration_no'],
                },
              ),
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
