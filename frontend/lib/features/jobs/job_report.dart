import 'dart:ui';

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import 'fiqz_parts.dart';

const reportReasons = {
  'asks_for_money': 'Asks me to pay money first',
  'suspicious_contact':
      'Wants me to apply through a phone number, chat app or outside link',
  'not_a_real_job': 'Does not look like a real job',
  'unfair_requirements': 'Asks for age, gender, race or religion',
  'wrong_details': 'Salary, location or details are wrong',
  'other': 'Something else',
};

// Returns the report body, or null when the seeker cancels.
Future<Map<String, dynamic>?> askJobReport(BuildContext context, Map job) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      barrierColor: Fiqz.backdrop,
      builder: (context) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: _ReportDialog(job: job),
      ),
    );

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.job});
  final Map job;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  String? reason;
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Dialog(
      backgroundColor: Color.alphaBlend(t.card, t.sceneBase),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fiqz.tileRadius),
      ),
      child: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 26),
          child: DefaultTextStyle(
            style: Fiqz.textStyle.copyWith(color: t.text),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Report ${widget.job['title']}',
                  style: fiqzText(18, weight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'An admin checks every report. The company does not see who reported it.',
                  style: fiqzText(13, color: t.textSub),
                ),
                const SizedBox(height: 12),
                RadioGroup<String>(
                  groupValue: reason,
                  onChanged: (v) => setState(() => reason = v),
                  child: Column(
                    children: [
                      for (final entry in reportReasons.entries)
                        RadioListTile<String>(
                          key: Key('reason-${entry.key}'),
                          value: entry.key,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry.value, style: fiqzText(14)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('report-note'),
                  controller: note,
                  style: Fiqz.textStyle.copyWith(color: t.text),
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: fiqzInput(t, hint: 'What happened? (optional)'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FiqzButton(
                        'Send report',
                        primary: true,
                        onPressed: reason == null
                            ? null
                            : () => Navigator.pop(context, {
                                'reason': reason,
                                'note': note.text.trim(),
                              }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FiqzButton(
                      'Cancel',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
