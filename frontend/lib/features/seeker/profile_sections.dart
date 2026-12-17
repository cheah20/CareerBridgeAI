import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import 'fathiyah_parts.dart';
import 'profile_header.dart';

class ProfileField extends StatelessWidget {
  const ProfileField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
    this.readOnly = false,
    this.maxLines = 1,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool readOnly;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    enabled: enabled,
    readOnly: readOnly,
    controller: controller,
    decoration: InputDecoration(labelText: label),
    maxLines: maxLines,
    onChanged: onChanged,
  );
}

class AboutSection extends StatelessWidget {
  const AboutSection({
    super.key,
    required this.summary,
    required this.editing,
    required this.busy,
    required this.onEdit,
    this.onChanged,
  });

  final TextEditingController summary;
  final bool editing;
  final bool busy;
  final VoidCallback onEdit;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = summary.text.trim();
    return ProfileSection(
      title: 'About',
      editing: editing,
      busy: busy,
      onEdit: onEdit,
      children: [
        if (editing)
          ProfileField(
            controller: summary,
            label: 'Summary',
            enabled: !busy,
            maxLines: 4,
            onChanged: onChanged,
          )
        else if (text.isEmpty)
          const FathiyahMuted('No summary added yet.')
        else
          Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: GlassTokens.of(context).text),
          ),
      ],
    );
  }
}

class PreferencesSection extends StatelessWidget {
  const PreferencesSection({
    super.key,
    required this.years,
    required this.locations,
    required this.editing,
    required this.busy,
    required this.onEdit,
    required this.onRefresh,
  });

  final TextEditingController years;
  final TextEditingController locations;
  final bool editing;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController controller, String label) =>
        ProfileField(
          controller: controller,
          label: label,
          enabled: !busy,
          readOnly: !editing,
          onChanged: (_) => onRefresh(),
        );
    return ProfileSection(
      title: 'Work preferences',
      editing: editing,
      busy: busy,
      onEdit: onEdit,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final yearField = field(years, 'Years of experience');
            final placeField = field(locations, 'Locations (comma separated)');
            if (constraints.maxWidth < 480) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [yearField, placeField],
              );
            }
            return Row(
              children: [
                Expanded(child: yearField),
                const SizedBox(width: 12),
                Expanded(child: placeField),
              ],
            );
          },
        ),
      ],
    );
  }
}

List<Map<String, dynamic>> certificationValues(String text) {
  final rows = jsonDecode(text) as List;
  return [
    for (final row in rows.whereType<Map>())
      if ('${row['name'] ?? ''}'.trim().isNotEmpty)
        {
          'name': '${row['name']}'.trim(),
          'issuer': '${row['issuer'] ?? ''}'.trim().isEmpty
              ? null
              : '${row['issuer']}'.trim(),
          'year': row['year'] is int
              ? row['year']
              : int.tryParse('${row['year'] ?? ''}'),
        },
  ];
}

class CertificationsSection extends StatelessWidget {
  const CertificationsSection({
    super.key,
    required this.controller,
    required this.editing,
    required this.busy,
    required this.onEdit,
    required this.onRefresh,
  });

  final TextEditingController controller;
  final bool editing;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final rows = (jsonDecode(controller.text) as List)
        .cast<Map<String, dynamic>>();
    void save() => controller.text = jsonEncode(rows);
    const meta = {'name': 'Name', 'issuer': 'Issuer', 'year': 'Year'};
    return ProfileSection(
      title: 'Certifications',
      editing: editing,
      busy: busy,
      onEdit: onEdit,
      children: [
        if (rows.isEmpty) const Text('No certifications added yet.'),
        for (final (index, row) in rows.indexed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (editing)
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            rows.removeAt(index);
                            save();
                            onRefresh();
                          },
                    child: const Text('Remove'),
                  ),
                ),
              if (editing)
                LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final entry in meta.entries)
                        SizedBox(
                          width: (constraints.maxWidth - 12) / 2,
                          child: TextFormField(
                            key: ValueKey(
                              'certification-$index-${entry.key}-${row[entry.key]}',
                            ),
                            enabled: !busy,
                            initialValue: '${row[entry.key] ?? ''}',
                            decoration: InputDecoration(labelText: entry.value),
                            keyboardType: entry.key == 'year'
                                ? TextInputType.number
                                : null,
                            onChanged: (value) {
                              row[entry.key] = entry.key == 'year'
                                  ? int.tryParse(value)
                                  : value;
                              save();
                            },
                          ),
                        ),
                    ],
                  ),
                )
              else
                _certView(context, row),
            ],
          ),
        if (editing)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              onPressed: busy
                  ? null
                  : () {
                      rows.add({});
                      save();
                      onRefresh();
                    },
              label: const Text('Add certification'),
            ),
          ),
      ],
    );
  }

  Widget _certView(BuildContext context, Map<String, dynamic> row) {
    final t = GlassTokens.of(context);
    final name = '${row['name'] ?? ''}'.trim();
    final issuer = '${row['issuer'] ?? ''}'.trim();
    final year = row['year'] == null || '${row['year']}'.trim().isEmpty
        ? ''
        : '${row['year']}';
    final detail = [
      if (issuer.isNotEmpty) issuer,
      if (year.isNotEmpty) year,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          name.isEmpty ? 'Certification name not added' : name,
          style: TextStyle(fontWeight: FontWeight.w600, color: t.text),
        ),
        if (detail.isNotEmpty)
          Text(detail, style: TextStyle(fontSize: 13, color: t.textSub)),
      ],
    );
  }
}
