import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

const languageOptions = [
  'Malay',
  'English',
  'Mandarin',
  'Tamil',
  'Cantonese',
  'Hokkien',
  'Arabic',
  'Japanese',
  'Korean',
];

const languageLevels = ['Basic', 'Conversational', 'Professional', 'Native'];

class LanguageList extends StatelessWidget {
  const LanguageList({super.key, required this.languages});

  final List<Map<String, String>> languages;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    if (languages.isEmpty) {
      return Text('Not added yet', style: TextStyle(color: t.textSub));
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final row in languages)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: t.row,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: t.cardEdge),
            ),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  row['name'] ?? '',
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                ),
                if ((row['level'] ?? '').isNotEmpty)
                  Text(
                    row['level']!,
                    style: TextStyle(fontSize: 13, color: t.textSub),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class LanguagePicker extends StatefulWidget {
  const LanguagePicker({
    super.key,
    required this.languages,
    required this.onChanged,
    this.busy = false,
  });

  final List<Map<String, String>> languages;
  final ValueChanged<List<Map<String, String>>> onChanged;
  final bool busy;

  @override
  State<LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<LanguagePicker> {
  final input = TextEditingController();

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void add(String raw) {
    final typed = raw.trim();
    if (typed.isEmpty) return;
    final match = languageOptions
        .where((name) => name.toLowerCase() == typed.toLowerCase())
        .firstOrNull;
    final name = match ?? typed;
    if (widget.languages.any(
      (row) => (row['name'] ?? '').toLowerCase() == name.toLowerCase(),
    )) {
      input.clear();
      return;
    }
    widget.onChanged([
      ...widget.languages,
      {'name': name, 'level': ''},
    ]);
    input.clear();
  }

  void setLevel(int index, String? level) {
    final next = [
      for (final row in widget.languages) Map<String, String>.from(row),
    ];
    next[index]['level'] = level ?? '';
    widget.onChanged(next);
  }

  void remove(int index) {
    widget.onChanged([...widget.languages]..removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    final added = {
      for (final row in widget.languages) (row['name'] ?? '').toLowerCase(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (widget.languages.isEmpty)
          const Text('No languages added yet.')
        else
          for (final (index, row) in widget.languages.indexed)
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    row['name'] ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: DropdownButton<String>(
                    value: (row['level'] ?? '').isEmpty ? null : row['level'],
                    hint: const Text('Level'),
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final level in languageLevels)
                        DropdownMenuItem(value: level, child: Text(level)),
                    ],
                    onChanged: widget.busy
                        ? null
                        : (level) => setLevel(index, level),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove ${row['name']}',
                  icon: const Icon(Icons.close),
                  onPressed: widget.busy ? null : () => remove(index),
                ),
              ],
            ),
        TextField(
          enabled: !widget.busy,
          controller: input,
          decoration: InputDecoration(
            labelText: 'Add a language',
            suffixIcon: IconButton(
              tooltip: 'Add language',
              icon: const Icon(Icons.add),
              onPressed: widget.busy ? null : () => add(input.text),
            ),
          ),
          onSubmitted: add,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final language in languageOptions)
              if (!added.contains(language.toLowerCase()))
                ActionChip(
                  label: Text(language),
                  onPressed: widget.busy ? null : () => add(language),
                ),
          ],
        ),
      ],
    );
  }
}
