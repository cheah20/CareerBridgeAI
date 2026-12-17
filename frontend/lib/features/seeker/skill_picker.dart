import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import 'seeker_api.dart';

const _unknownNote =
    'Skills marked "Not in catalogue" are saved as typed and not used for matching.';

class SkillChips extends StatelessWidget {
  const SkillChips({super.key, required this.skills, this.catalogue});

  final List<String> skills;
  final SkillCatalogue? catalogue;

  @override
  Widget build(BuildContext context) {
    if (skills.isEmpty) {
      return const Text('No skills added yet.');
    }
    final unknown = catalogue == null
        ? 0
        : skills.where((skill) => !catalogue!.knows(skill)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final skill in skills)
              SkillTag(skill: skill, known: catalogue?.knows(skill) ?? true),
          ],
        ),
        if (unknown > 0)
          Text(
            _unknownNote,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: GlassTokens.of(context).textSub),
          ),
      ],
    );
  }
}

class SkillTag extends StatelessWidget {
  const SkillTag({
    super.key,
    required this.skill,
    required this.known,
    this.onRemove,
  });

  final String skill;
  final bool known;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(12, 6, onRemove == null ? 12 : 4, 6),
      decoration: BoxDecoration(
        color: t.row,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: known ? t.cardEdge : t.warning.withValues(alpha: 0.5),
        ),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 2,
        children: [
          Text(
            skill,
            style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
          ),
          if (!known)
            Text(
              'Not in catalogue',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: t.warning,
              ),
            ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove $skill',
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(),
              iconSize: 16,
              onPressed: onRemove,
              icon: Icon(Icons.close, color: t.textSub),
            ),
        ],
      ),
    );
  }
}

class SkillPicker extends ConsumerStatefulWidget {
  const SkillPicker({
    super.key,
    required this.skills,
    required this.onChanged,
    this.busy = false,
  });

  final List<String> skills;
  final ValueChanged<List<String>> onChanged;
  final bool busy;

  @override
  ConsumerState<SkillPicker> createState() => _SkillPickerState();
}

class _SkillPickerState extends ConsumerState<SkillPicker> {
  final query = TextEditingController();
  List<String> hits = [];

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void add(SkillCatalogue catalogue, String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    final name = catalogue.canonical(text) ?? text;
    final exists = widget.skills.any(
      (skill) =>
          (catalogue.canonical(skill) ?? skill).toLowerCase() ==
          name.toLowerCase(),
    );
    if (!exists) {
      widget.onChanged([...widget.skills, name]);
    }
    query.clear();
    setState(() => hits = []);
  }

  void remove(String skill) {
    widget.onChanged([
      for (final item in widget.skills)
        if (item != skill) item,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(skillCatalogueProvider);
    return catalogue.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) => Text('The skill catalogue is unavailable: $e'),
      data: (catalogue) => _picker(catalogue),
    );
  }

  Widget _picker(SkillCatalogue catalogue) {
    final t = GlassTokens.of(context);
    final unknown = widget.skills
        .where((skill) => !catalogue.knows(skill))
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (widget.skills.isEmpty)
          const Text('No skills added yet.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final skill in widget.skills)
                SkillTag(
                  skill: skill,
                  known: catalogue.knows(skill),
                  onRemove: widget.busy ? null : () => remove(skill),
                ),
            ],
          ),
        if (unknown > 0)
          Text(
            _unknownNote,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: t.textSub),
          ),
        TextField(
          enabled: !widget.busy,
          controller: query,
          decoration: InputDecoration(
            labelText: 'Search skills',
            hintText: 'Type 2 letters to search or add your own',
            suffixIcon: IconButton(
              tooltip: 'Add skill',
              icon: const Icon(Icons.add),
              onPressed: widget.busy ? null : () => add(catalogue, query.text),
            ),
          ),
          onChanged: (value) {
            setState(() => hits = catalogue.suggest(value));
          },
          onSubmitted: (value) => add(catalogue, value),
        ),
        if (hits.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in hits)
                ActionChip(
                  label: Text(name),
                  onPressed: widget.busy ? null : () => add(catalogue, name),
                ),
            ],
          ),
      ],
    );
  }
}
