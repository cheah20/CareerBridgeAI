part of 'admin_workspace.dart';

const _reasons = {
  'skills': 'Skills',
  'experience': 'Experience',
  'availability': 'Availability',
  'role_closed': 'Role closed',
  'other_candidate': 'Other candidate',
  'missing_certificate': 'Missing certificate',
};

String _recordsKey(List<Map> records) =>
    records.map((r) => '${r['month']}:${r['reason']}:${r['count']}').join('|');

double _barScale(int i, int total, double t) {
  final start = total < 2 ? 0.0 : i * .5 / (total - 1);
  final end = total < 2 ? 1.0 : start + .5;
  return Curves.easeOutBack
      .transform(Interval(start, end).transform(t))
      .clamp(0, 1.2);
}

void _exportTrends(List<Map> records) {
  final csv = StringBuffer('Month,Reason,Count\r\n');
  for (final row in records) {
    final month = row['month'];
    final reason = _reasons[row['reason']];
    final count = int.tryParse('${row['count']}');
    if (month is String &&
        RegExp(r'^\d{4}-\d{2}$').hasMatch(month) &&
        reason != null &&
        count != null &&
        count >= 5) {
      csv.write('$month,$reason,$count\r\n');
    }
  }
  unawaited(downloadTrends(csv.toString()));
}

class _RejectionTrends extends StatefulWidget {
  const _RejectionTrends({required this.records});

  final List<Map> records;

  @override
  State<_RejectionTrends> createState() => _RejectionTrendsState();
}

class _RejectionTrendsState extends State<_RejectionTrends>
    with SingleTickerProviderStateMixin {
  final _selected = _reasons.keys.toSet();
  late final _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late String _seen;

  @override
  void initState() {
    super.initState();
    _seen = _recordsKey(widget.records);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_grow.isAnimating || _grow.isCompleted) return;
    _replay();
  }

  @override
  void didUpdateWidget(covariant _RejectionTrends old) {
    super.didUpdateWidget(old);
    final records = _recordsKey(widget.records);
    if (records == _seen) return;
    _seen = records;
    _replay();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  void _replay() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _grow.value = 1;
    } else {
      _grow.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grid = <String, Map<String, int?>>{};
    for (final row in widget.records) {
      final month = row['month'];
      final reason = row['reason'];
      if (month is String && reason is String && _reasons.containsKey(reason)) {
        final count = int.tryParse('${row['count']}');
        (grid[month] ??= {})[reason] = count != null && count >= 5
            ? count
            : null;
      }
    }
    if (grid.isEmpty) return const Text('No rejection reasons recorded yet.');

    final months = grid.keys.toList()..sort();
    final reasons = _reasons.keys.toList();
    int count(String month, String reason) => grid[month]?[reason] ?? 0;
    int monthTotal(String month) =>
        _selected.fold(0, (sum, reason) => sum + count(month, reason));
    final totals = {
      for (final reason in reasons)
        reason: months.fold(0, (int sum, month) => sum + count(month, reason)),
    };
    final ranked = reasons.toList()
      ..sort((a, b) => totals[b]!.compareTo(totals[a]!));
    final total = totals.values.fold(0, (sum, count) => sum + count);
    final peak = months.map(monthTotal).fold(0, (a, b) => a > b ? a : b);
    String? improving;
    var biggestDrop = 0;
    for (final reason in reasons) {
      if ([months.first, months.last].any(
        (month) =>
            grid[month]!.containsKey(reason) && grid[month]![reason] == null,
      )) {
        continue;
      }
      final drop = count(months.first, reason) - count(months.last, reason);
      if (drop > biggestDrop) {
        biggestDrop = drop;
        improving = reason;
      }
    }
    final now = DateTime.parse('${months.last}-01');
    final previous = DateTime(
      now.year,
      now.month - 1,
    ).toIso8601String().substring(0, 7);
    final latest = reasons.fold(
      0,
      (sum, reason) => sum + count(months.last, reason),
    );
    final prior = reasons.fold(
      0,
      (sum, reason) => sum + count(previous, reason),
    );
    const needsTwoMonths = 'Needs two months of data';
    final theme = Theme.of(context).textTheme;
    String share(String reason) =>
        total == 0 ? '0%' : '${(100 * totals[reason]! / total).round()}%';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gaps.card,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gaps.card,
            children: [
              for (final (label, value, detail) in [
                (
                  'Total visible rejections',
                  '$total',
                  'Across recorded months',
                ),
                (
                  'Top visible reason',
                  total == 0 ? 'Unavailable' : _reasons[ranked.first]!,
                  total == 0
                      ? null
                      : '${share(ranked.first)} of visible rejections',
                ),
                (
                  'Latest month change',
                  months.first.compareTo(previous) <= 0
                      ? '${latest - prior}'
                      : needsTwoMonths,
                  'Change in visible rejections',
                ),
                (
                  'Fastest improving issue',
                  months.length < 2
                      ? needsTwoMonths
                      : improving == null
                      ? 'Unavailable'
                      : _reasons[improving]!,
                  improving == null
                      ? null
                      : '$biggestDrop fewer across the period',
                ),
              ])
                Expanded(
                  child: GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label),
                        Text(
                          value,
                          style: theme.titleLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (detail != null)
                          Text(detail, style: theme.bodySmall),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gaps.card,
            children: [
              Text(
                'Monthly rejection counts by reason',
                style: theme.titleLarge,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final (index, reason) in reasons.indexed)
                    FilterChip(
                      avatar: Icon(
                        Icons.circle,
                        size: OngPalette.dotSize,
                        color: OngPalette.trends[index],
                      ),
                      label: Text(_reasons[reason]!),
                      selected: _selected.contains(reason),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _selected.add(reason);
                        } else {
                          _selected.remove(reason);
                        }
                        _replay();
                      }),
                    ),
                ],
              ),
              if (peak == 0)
                const Text('No visible counts for the selected reasons.')
              else
                RepaintBoundary(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: AnimatedBuilder(
                      animation: _grow,
                      builder: (context, _) => Row(
                        spacing: Gaps.card,
                        children: [
                          for (final (i, month) in months.indexed)
                            Column(
                              children: [
                                SizedBox(
                                  height: OngPalette.chartHeight,
                                  width: 68,
                                  child: ClipRect(
                                    // minHeight 0 so bars sit on the baseline, not the top
                                    child: OverflowBox(
                                      alignment: Alignment.bottomCenter,
                                      minHeight: 0,
                                      maxHeight: double.infinity,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final (index, reason)
                                              in reasons.indexed)
                                            if (_selected.contains(reason) &&
                                                count(month, reason) > 0)
                                              Tooltip(
                                                message:
                                                    '${_reasons[reason]}: ${count(month, reason)}',
                                                child: ColoredBox(
                                                  color:
                                                      OngPalette.trends[index],
                                                  child: SizedBox(
                                                    width: 48,
                                                    height:
                                                        OngPalette.chartHeight *
                                                        count(month, reason) /
                                                        peak *
                                                        _barScale(
                                                          i,
                                                          months.length,
                                                          _grow.value,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Text(month),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Gaps.card,
          children: [
            Expanded(
              child: GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Gaps.card,
                  children: [
                    Text('Reason share breakdown', style: theme.titleLarge),
                    for (final reason in ranked) ...[
                      Text(
                        '${_reasons[reason]} · ${share(reason)} (${totals[reason]})',
                      ),
                      LinearProgressIndicator(
                        value: total == 0 ? 0 : totals[reason]! / total,
                        color: OngPalette.trends[reasons.indexOf(reason)],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Monthly count matrix', style: theme.titleLarge),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        horizontalMargin: 8,
                        columnSpacing: 12,
                        columns: [
                          const DataColumn(label: Text('Month')),
                          for (final label in _reasons.values)
                            DataColumn(label: Text(label)),
                        ],
                        rows: [
                          for (final month in months.reversed)
                            DataRow(
                              cells: [
                                DataCell(Text(month)),
                                for (final reason in reasons)
                                  DataCell(
                                    Text(
                                      grid[month]!.containsKey(reason)
                                          ? '${grid[month]![reason] ?? 'Fewer than 5'}'
                                          : '0',
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
