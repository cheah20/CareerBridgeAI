import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/glass_tokens.dart';

const seekerFaq = [
  (
    'How is my match percentage worked out?',
    'It is the share of the job\'s required skills found in your saved resume. The card shows how many skills are covered and which are missing.',
  ),
  (
    'Why do some jobs open on Jooble?',
    'Jobs marked Jooble come from an outside job site. You apply on Jooble, and they have no match score because Jooble does not list their required skills.',
  ),
  (
    'Why do Jooble jobs disappear when I filter?',
    'Jooble does not give industry, work type, experience level or salary, so its jobs are hidden while any of those filters is set.',
  ),
  (
    'Why does my resume say the photo was removed?',
    'Photos of resumes are deleted once the text has been read. The skills and details taken from them stay in your profile.',
  ),
  (
    'Can I take back an application?',
    'Yes. Open My Applications and withdraw it. The recruiter sees that it was withdrawn.',
  ),
];

const recruiterFaq = [
  (
    'Does the AI decide who gets the job?',
    'No. Applicants are listed in arrival order unless you choose to sort by AI match. The score helps; you decide.',
  ),
  (
    'Why is my job post not visible to job seekers yet?',
    'Submitted and reopened posts are reviewed by an Admin first. They show to job seekers once approved.',
  ),
  (
    'Does saving an interview send an invitation?',
    'No. Saving it moves the application to Interview and opens an invitation email draft. Nothing is sent until you approve that email.',
  ),
  (
    'What is an evidence report?',
    'A rules-only summary of how an application meets the job\'s requirements. It never ranks, filters or contacts anyone.',
  ),
];

/// Questions that open in place; several can be open at once.
// look and motion from lucianlabs.dev/uxui-prompt/#424 (MIT, Seokwoooo)
class Faq extends StatefulWidget {
  const Faq(this.items, {super.key});

  final List<(String, String)> items;

  @override
  State<Faq> createState() => _FaqState();
}

class _FaqState extends State<Faq> {
  final _open = <int>{};
  late final _rows = [for (final _ in widget.items) FocusNode()];

  @override
  void dispose() {
    for (final n in _rows) {
      n.dispose();
    }
    super.dispose();
  }

  // arrows wrap around the list; Home and End jump to the ends
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final n = _rows.length;
    final at = _rows.indexWhere((row) => row.hasFocus);
    if (at < 0) return KeyEventResult.ignored;
    final to = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => (at + 1) % n,
      LogicalKeyboardKey.arrowUp => (at - 1 + n) % n,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => n - 1,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    _rows[to].requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final all = _open.length == widget.items.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Common questions',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(
                () => all
                    ? _open.clear()
                    : _open.addAll(
                        List.generate(widget.items.length, (i) => i),
                      ),
              ),
              child: Text(all ? 'Collapse all' : 'Expand all'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _key,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.cardEdge),
              boxShadow: [
                BoxShadow(
                  color: t.shadow,
                  offset: const Offset(0, 1),
                  blurRadius: 2,
                ),
                BoxShadow(
                  color: t.shadowStrong,
                  offset: const Offset(0, 20),
                  blurRadius: 40,
                  spreadRadius: -26,
                ),
              ],
            ),
            child: Column(
              children: [
                for (final (i, (question, answer)) in widget.items.indexed) ...[
                  if (i > 0) Divider(height: 1, color: t.cardEdge),
                  _Item(
                    node: _rows[i],
                    question: question,
                    answer: answer,
                    open: _open.contains(i),
                    onTap: () => setState(
                      () => _open.contains(i) ? _open.remove(i) : _open.add(i),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.node,
    required this.question,
    required this.answer,
    required this.open,
    required this.onTap,
  });

  final FocusNode node;
  final String question;
  final String answer;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    Duration ms(int value) => Duration(milliseconds: still ? 0 : value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          button: true,
          child: InkWell(
            focusNode: node,
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            hoverColor: t.row,
            focusColor: Colors.transparent,
            child: ListenableBuilder(
              listenable: node,
              builder: (context, child) => Container(
                constraints: const BoxConstraints(minHeight: 50),
                // 2px accent ring for keyboard focus, drawn inside the row
                foregroundDecoration: node.hasFocus
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: t.accent, width: 2),
                      )
                    : null,
                child: child,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Text(
                        question,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.27,
                          color: t.text,
                        ),
                      ),
                    ),
                    AnimatedRotation(
                      turns: open ? .5 : 0,
                      duration: ms(550),
                      curve: const Cubic(.3, 1.6, .5, 1),
                      child: Icon(Icons.expand_more, color: t.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // the text stays while the row folds, so closing fades instead of blinking
        TweenAnimationBuilder<double>(
          tween: Tween(end: open ? 1 : 0),
          duration: ms(450),
          curve: const Cubic(.25, 1, .35, 1),
          builder: (context, h, child) => ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: h.clamp(0, 1),
              child: h == 0 && !open ? const SizedBox.shrink() : child,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 46, 14),
            child: _Reveal(
              key: ValueKey(open),
              open: open,
              still: still,
              child: Text(
                answer,
                style: TextStyle(fontSize: 12, height: 1.6, color: t.textSub),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// opening: fade in after .1s and drop 6px into place; closing: quick fade and lift
class _Reveal extends StatelessWidget {
  const _Reveal({
    super.key,
    required this.open,
    required this.still,
    required this.child,
  });

  final bool open;
  final bool still;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (still) return open ? child : const SizedBox.shrink();
    final total = open ? 580 : 300;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (context, v, child) {
        double part(double from, double length, Curve curve) =>
            curve.transform(((v * total - from) / length).clamp(0, 1));
        final fade = open
            ? part(100, 350, Curves.ease)
            : 1 - part(0, 200, Curves.linear);
        final lift = open
            ? 1 - part(80, 500, const Cubic(.3, 1.4, .5, 1))
            : part(0, 300, Curves.ease);
        return Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(0, -6 * lift),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
