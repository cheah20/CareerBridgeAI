import 'package:flutter/material.dart';

const brainInk = Color(0xFFE9EDF6);
const brainMuted = Color(0xFF94A5C3);
const brainCanvas = Color(0xFF0B1224);
const brainEdge = Color(0xFF8AA8FF);

Color statusColor(Object? status) => switch (status) {
  'ok' || 'done' || 'completed' => const Color(0xFF46C79A),
  'running' || 'preparing' => const Color(0xFF8AA8FF),
  'waiting' ||
  'pending' ||
  'paused_for_user' ||
  'paused_for_approval' ||
  'scheduled' => const Color(0xFFC9A3FF),
  'retry' || 'blocked' || 'recovered' => const Color(0xFFE6AE4F),
  'failed' => const Color(0xFFEF7D7D),
  _ => const Color(0xFF75819C),
};

String words(Object? value) => '${value ?? ''}'.replaceAll('_', ' ');

/// Something on the canvas that can be clicked.
class BrainHit {
  const BrainHit(
    this.rect,
    this.kind, {
    this.item,
    this.step,
    this.role,
    this.dot = false,
  });
  final Rect rect;
  final bool dot;
  final String kind; // brain, role, run, step, event
  final Map? item;
  final Map? step;
  final Map? role;
}

class BrainRow {
  BrainRow(this.item, this.y);
  final Map item;
  final double y;
}

class BrainBlock {
  BrainBlock(this.role, this.rows, this.y);
  final Map role;
  final List<BrainRow> rows;
  final double y;
}

/// Where every node and dot sits; shared by the painter and tap handling.
class BrainLayout {
  BrainLayout._(this.size, this.blocks, this.hits, this.expanded);

  static const width = 1000.0;
  static const rowHeight = 30.0;
  static const stepHeight = 22.0;
  static const dotX = 640.0;
  static const dotGap = 18.0;
  static const maxDots = 24;
  static const maxRows = 120;
  static const brain = Offset(90, 0);

  final Size size;
  final List<BrainBlock> blocks;
  final List<BrainHit> hits;
  final Set<String> expanded;

  double get middle => size.height / 2;

  factory BrainLayout.build(
    List<Map> roles,
    List<Map> items,
    Set<String> expanded,
  ) {
    final blocks = <BrainBlock>[];
    var y = 40.0;
    for (final role in roles) {
      final mine = items.where((item) => item['role'] == role['id']).toList()
        ..sort(
          (a, b) => '${b['updated_at'] ?? b['at']}'.compareTo(
            '${a['updated_at'] ?? a['at']}',
          ),
        );
      if (mine.isEmpty) continue;
      final start = y;
      final rows = <BrainRow>[];
      for (final item in mine.take(maxRows)) {
        rows.add(BrainRow(item, y));
        y += rowHeight;
        if (expanded.contains(item['id'])) {
          y += _steps(item).length * stepHeight;
        }
      }
      blocks.add(BrainBlock(role, rows, (start + y - rowHeight) / 2 + 10));
      y += 24;
    }
    final size = Size(width, y + 20 < 420 ? 420 : y + 20);
    final hits = <BrainHit>[
      BrainHit(
        Rect.fromCircle(center: Offset(brain.dx, size.height / 2), radius: 30),
        'brain',
      ),
    ];
    for (final block in blocks) {
      hits.add(
        BrainHit(
          Rect.fromCircle(center: Offset(290, block.y), radius: 16),
          'role',
          role: block.role,
        ),
      );
      for (final row in block.rows) {
        final item = row.item;
        final cy = row.y + 10;
        final event =
            item['kind'] == 'analysis' ||
            item['kind'] == 'application' ||
            item['kind'] == 'event';
        hits.add(
          BrainHit(
            Rect.fromLTRB(418, cy - 12, dotX - 12, cy + 12),
            event ? 'event' : 'run',
            item: item,
          ),
        );
        final steps = _steps(item);
        for (var i = 0; i < steps.length && i < maxDots; i++) {
          hits.add(
            BrainHit(
              Rect.fromCircle(center: Offset(dotX + i * dotGap, cy), radius: 9),
              'step',
              item: item,
              step: steps[i],
              dot: true,
            ),
          );
        }
        if (expanded.contains(item['id'])) {
          for (var i = 0; i < steps.length; i++) {
            final sy = cy + rowHeight - 6 + i * stepHeight;
            hits.add(
              BrainHit(
                Rect.fromLTRB(448, sy - 10, width - 20, sy + 10),
                'step',
                item: item,
                step: steps[i],
              ),
            );
          }
        }
      }
    }
    return BrainLayout._(size, blocks, hits, expanded);
  }

  static List<Map> _steps(Map item) =>
      (item['steps'] as List? ?? const []).whereType<Map>().toList();

  /// Centre of a run's step dot, in canvas units.
  Offset? dot(String id, int index) {
    for (final hit in hits) {
      if (hit.dot &&
          hit.item?['id'] == id &&
          _steps(hit.item!).indexOf(hit.step!) == index) {
        return hit.rect.center;
      }
    }
    return null;
  }

  /// Centre of a run's label, in canvas units.
  Offset? label(String id) {
    for (final hit in hits) {
      if ((hit.kind == 'run' || hit.kind == 'event') && hit.item?['id'] == id) {
        return hit.rect.center;
      }
    }
    return null;
  }

  BrainHit? hitAt(Offset point) {
    // dots sit on top of labels, so the last match wins
    for (final hit in hits.reversed) {
      if (hit.rect.contains(point)) return hit;
    }
    return null;
  }
}

class BrainPainter extends CustomPainter {
  BrainPainter(this.layout, this.zoom, this.fresh, this.summary);
  final BrainLayout layout;
  final double zoom;
  final Set<String> fresh;
  final String summary;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(zoom);
    final mid = layout.middle;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = brainEdge.withValues(alpha: 0.45);
    canvas.drawCircle(
      Offset(BrainLayout.brain.dx, mid),
      30,
      Paint()
        ..color = const Color(0x55C9A3FF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawCircle(
      Offset(BrainLayout.brain.dx, mid),
      22,
      Paint()..color = const Color(0xFFC9A3FF),
    );
    _text(
      canvas,
      'CareerBridge brain',
      Offset(90, mid + 36),
      bold: true,
      centre: true,
    );
    _text(canvas, summary, Offset(90, mid + 54), muted: true, centre: true);
    for (final block in layout.blocks) {
      canvas.drawPath(_curve(Offset(112, mid), Offset(279, block.y)), edge);
      canvas.drawCircle(Offset(290, block.y), 11, Paint()..color = brainCanvas);
      canvas.drawCircle(
        Offset(290, block.y),
        11,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = brainEdge,
      );
      _text(
        canvas,
        '${block.role['title']}',
        Offset(290, block.y - 30),
        bold: true,
        centre: true,
      );
      for (final row in block.rows) {
        final item = row.item;
        final cy = row.y + 10;
        final colour = statusColor(item['status']);
        final isNew = fresh.contains(item['id']);
        canvas.drawPath(_curve(Offset(301, block.y), Offset(420, cy)), edge);
        if (isNew) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(414, cy - 13, BrainLayout.width - 10, cy + 13),
              const Radius.circular(13),
            ),
            Paint()..color = const Color(0x33F0D58A),
          );
        }
        canvas.drawCircle(Offset(426, cy), 6, Paint()..color = colour);
        final name = item['type'] ?? item['agent'] ?? item['kind'];
        _text(
          canvas,
          '${words(name)} ${item['short'] ?? ''}',
          Offset(440, cy - 8),
        );
        final steps = BrainLayout._steps(item);
        final shown = steps.length.clamp(0, BrainLayout.maxDots);
        if (shown > 1) {
          canvas.drawLine(
            Offset(BrainLayout.dotX, cy),
            Offset(BrainLayout.dotX + (shown - 1) * BrainLayout.dotGap, cy),
            Paint()
              ..strokeWidth = 2
              ..color = colour.withValues(alpha: 0.5),
          );
        }
        for (var i = 0; i < shown; i++) {
          final centre = Offset(BrainLayout.dotX + i * BrainLayout.dotGap, cy);
          canvas.drawCircle(centre, 7, Paint()..color = brainCanvas);
          canvas.drawCircle(
            centre,
            5.5,
            Paint()..color = statusColor(steps[i]['status']),
          );
        }
        if (steps.length > shown) {
          _text(
            canvas,
            '+${steps.length - shown}',
            Offset(BrainLayout.dotX + shown * BrainLayout.dotGap, cy - 7),
            muted: true,
          );
        }
        if (layout.expanded.contains(item['id'])) {
          for (var i = 0; i < steps.length; i++) {
            final s = steps[i];
            final sy =
                cy + BrainLayout.rowHeight - 6 + i * BrainLayout.stepHeight;
            canvas.drawCircle(
              Offset(456, sy),
              4,
              Paint()..color = statusColor(s['status']),
            );
            _text(
              canvas,
              '${s['n']}. ${words(s['tool'])} · ${s['status']} · ${s['ms'] ?? 0} ms',
              Offset(468, sy - 7),
              muted: true,
            );
          }
        }
      }
    }
  }

  Path _curve(Offset a, Offset b) {
    final bend = (b.dx - a.dx) / 2;
    return Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx + bend, a.dy, b.dx - bend, b.dy, b.dx, b.dy);
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    bool bold = false,
    bool muted = false,
    bool centre = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: muted ? brainMuted : brainInk,
          fontSize: muted ? 11 : 13,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 360);
    painter.paint(canvas, centre ? at - Offset(painter.width / 2, 0) : at);
  }

  @override
  bool shouldRepaint(BrainPainter old) =>
      old.layout != layout ||
      old.zoom != zoom ||
      old.summary != summary ||
      old.fresh.length != fresh.length ||
      !old.fresh.containsAll(fresh);
}
