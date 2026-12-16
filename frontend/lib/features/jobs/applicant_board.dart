import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/fiqz_palette.dart';
import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';
import '../../core/widgets/avatars.dart';
import 'job_widgets.dart';

part 'board_card.dart';

const boardStages = [
  'applied',
  'under_review',
  'shortlisted',
  'interview',
  'offer',
  'hired',
  'rejected',
  'withdrawn',
];

const _nextStage = {
  'applied': 'under_review',
  'under_review': 'shortlisted',
  'shortlisted': 'interview',
  'interview': 'offer',
  'offer': 'hired',
};

const _closed = ['hired', 'rejected', 'withdrawn'];
const _breakpoints = [960.0, 640.0, 300.0];
const _popCurve = Cubic(.3, 1.7, .5, 1);
const _landCurve = Cubic(.3, 1.2, .5, 1);
const _cardRadius = BorderRadius.all(Radius.circular(11));
const _colRadius = BorderRadius.all(Radius.circular(16));
const _badgeRadius = BorderRadius.all(Radius.circular(8));
const _pillRadius = BorderRadius.all(Radius.circular(999));
const _cardRound = Radius.circular(11);
const _menuBox = BoxConstraints(minWidth: 24, minHeight: 24);
const _padBottom = EdgeInsets.only(bottom: 6);
const _keyLeft = LogicalKeyboardKey.arrowLeft;
const _keyRight = LogicalKeyboardKey.arrowRight;
const _popTime = Duration(milliseconds: 400);
const _pointer = {PointerDeviceKind.mouse, PointerDeviceKind.trackpad};
const _touch = {PointerDeviceKind.touch, PointerDeviceKind.stylus};

typedef _F<T extends GestureRecognizer> =
    GestureRecognizerFactoryWithHandlers<T>;

// the backend only accepts the next stage, or rejecting an open application
List<String> allowedMoves(String status) =>
    _closed.contains(status) ? const [] : [?_nextStage[status], 'rejected'];

String _name(Map row) => '${row['applicant_name'] ?? 'Applicant unavailable'}';

String _id(Map row) => '${row['id']}';

TextStyle _bold(double size, Color color, [double? height]) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w800,
  color: color,
  height: height,
);

Duration _dur(bool calm, int ms) =>
    calm ? Duration.zero : Duration(milliseconds: ms);

Color _alpha(Color c, double a) => c.withValues(alpha: a);

int _cols(double w) => 1 + _breakpoints.where((b) => w >= b).length;

BoxShadow _sh(Color c, double y, double b, double s) =>
    BoxShadow(offset: Offset(0, y), blurRadius: b, spreadRadius: s, color: c);

BoxDecoration _cardBg(GlassTokens t, List<BoxShadow> shadows) => BoxDecoration(
  color: t.card,
  borderRadius: _cardRadius,
  border: Border.all(color: t.cardEdge),
  boxShadow: shadows,
);

// look and motion from lucianlabs.dev/uxui-prompt/#255 (MIT, Seokwoooo)
class ApplicantBoard extends StatefulWidget {
  const ApplicantBoard({
    super.key,
    required this.rows,
    required this.onOpen,
    required this.onMove,
  });

  final List<Map> rows;
  final ValueChanged<Map> onOpen;
  final void Function(Map row, String status) onMove;

  @override
  State<ApplicantBoard> createState() => _ApplicantBoardState();
}

class _ApplicantBoardState extends State<ApplicantBoard> {
  final _boardKey = GlobalKey();
  final _cardKeys = <String, GlobalKey>{};
  final _columnKeys = <String, GlobalKey>{};
  final _headerKeys = <String, GlobalKey>{};

  _Drag? _drag;
  Timer? _landTimer;
  Set<String> _popStatuses = {}, _pendingPop = {};
  ({String name, String target})? _pendingMove;
  String? _focusedId;
  String _announcement = '';

  Iterable<Map> _inColumn(String status) =>
      widget.rows.where((row) => '${row['status']}' == status);

  String _signature(List<Map> rows) =>
      rows.map((r) => '${r['id']}:${r['status']}').join('|');

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlight);
  }

  void _onHighlight(FocusHighlightMode _) {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ApplicantBoard old) {
    super.didUpdateWidget(old);
    if (_signature(old.rows) == _signature(widget.rows)) return;
    _popStatuses = _pendingPop;
    _pendingPop = {};
    final moved = _pendingMove;
    _pendingMove = null;
    if (moved != null) {
      _announcement = '${moved.name} moved to ${fieldLabel(moved.target)}';
    }
  }

  RenderBox? _box(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  Rect? _rect(GlobalKey? key) {
    final box = _box(key);
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  void _moveRow(Map row, String next) {
    _pendingPop = {'${row['status']}', next};
    _pendingMove = (name: _name(row), target: next);
    widget.onMove(row, next);
  }

  void _start(Map row, Offset pointer) {
    if (_drag != null) return;
    final id = _id(row), card = _rect(_cardKeys[id]), board = _box(_boardKey);
    if (card == null || board == null) return;
    final from = '${row['status']}';
    final idx = _inColumn(from).toList().indexWhere((r) => _id(r) == id);
    final local = board.globalToLocal(card.topLeft);
    final drag = _Drag(id, row, from, idx < 0 ? 0 : idx, local, card, pointer);
    setState(() {
      _drag = drag;
      _popStatuses = {};
      _pendingPop = {};
      _pendingMove = null;
    });
  }

  void _move(Offset pointer) {
    final d = _drag;
    if (d == null || d.landing) return;
    final board = _box(_boardKey);
    var hovered = d.from;
    for (final status in boardStages) {
      final rect = _rect(_columnKeys[status]);
      if (rect != null && rect.contains(pointer)) {
        hovered = status;
        break;
      }
    }
    final valid = hovered != d.from && allowedMoves(d.from).contains(hovered);
    final target = valid ? hovered : d.from;
    final index = target == d.from
        ? d.srcIdx
        : _insertIndex(target, pointer, d.id);
    setState(() {
      if (board != null) d.proxy = board.globalToLocal(pointer - d.grab);
      d.over = target;
      d.overIdx = index;
      d.valid = valid;
    });
  }

  int _insertIndex(String status, Offset pointer, String dragId) {
    final rows = _inColumn(status).where((r) => _id(r) != dragId).toList();
    for (var i = 0; i < rows.length; i++) {
      final rect = _rect(_cardKeys[_id(rows[i])]);
      if (rect != null && pointer.dy < rect.center.dy) return i;
    }
    return rows.length;
  }

  Offset? _slotLocal(String status, int index, String dragId) {
    final d = _drag!;
    final board = _box(_boardKey), col = _rect(_columnKeys[status]);
    if (board == null || col == null) return null;
    final rows = _inColumn(status).where((r) => _id(r) != dragId).toList();
    double top;
    if (rows.isEmpty) {
      final header = _rect(_headerKeys[status]);
      top = header == null ? col.top + 8 : header.bottom;
    } else {
      final atEnd = index >= rows.length;
      final rect = _rect(_cardKeys[_id(rows[atEnd ? rows.length - 1 : index])]);
      if (rect == null) return d.origin;
      final shift =
          d.over == status &&
              (atEnd ? d.overIdx <= rows.length - 1 : index >= d.overIdx)
          ? d.cardH + 6
          : 0.0;
      top = atEnd ? rect.bottom + 6 - shift : rect.top - shift;
    }
    return board.globalToLocal(Offset(col.left + 6, top));
  }

  void _end() {
    final d = _drag;
    if (d == null || d.landing) return;
    final from = d.from, target = d.over;
    final valid =
        d.valid && target != from && allowedMoves(from).contains(target);
    d.valid = valid;
    if (MediaQuery.disableAnimationsOf(context)) {
      _finish();
      return;
    }
    final slot = valid ? _slotLocal(target, d.overIdx, d.id) : d.origin;
    setState(() {
      d.landing = true;
      d.proxyTarget = slot ?? d.proxy;
    });
    _landTimer?.cancel();
    _landTimer = Timer(const Duration(milliseconds: 290), _finish);
  }

  void _cancelDrag() {
    final d = _drag;
    if (d == null || d.landing) return;
    d.valid = false;
    d.over = d.from;
    d.overIdx = d.srcIdx;
    _end();
  }

  void _finish() {
    _landTimer?.cancel();
    _landTimer = null;
    final d = _drag;
    final move = d != null && d.valid && d.over != d.from
        ? (d.row, d.over)
        : null;
    if (!mounted) return;
    setState(() => _drag = null);
    if (move != null) _moveRow(move.$1, move.$2);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlight);
    _landTimer?.cancel();
    super.dispose();
  }

  Widget _draggable(Map row, Widget child) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        PanGestureRecognizer: _F<PanGestureRecognizer>(
          () =>
              PanGestureRecognizer(supportedDevices: _pointer)
                ..dragStartBehavior = DragStartBehavior.down,
          (r) {
            r.onStart = (d) => _start(row, d.globalPosition);
            r.onUpdate = (d) => _move(d.globalPosition);
            r.onEnd = (_) => _end();
            r.onCancel = _cancelDrag;
          },
        ),
        // touch drags wait for a hold so the page can still scroll over the board
        LongPressGestureRecognizer: _F<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(supportedDevices: _touch),
          (r) {
            r.onLongPressStart = (d) => _start(row, d.globalPosition);
            r.onLongPressMoveUpdate = (d) => _move(d.globalPosition);
            r.onLongPressEnd = (_) => _end();
            r.onLongPressCancel = _cancelDrag;
          },
        ),
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final drag = _drag;
    final landing = drag?.landing ?? false;
    final dragShadow = landing
        ? _sh(t.shadow, 2, 4, -2)
        : _sh(t.shadowStrong, 18, 30, -12);
    return LayoutBuilder(
      builder: (context, c) {
        final maxWidth = c.maxWidth;
        final cols = _cols(maxWidth);
        const gap = 6.0;
        final inner = maxWidth - 28;
        final width = inner <= gap ? inner : (inner - gap * (cols - 1)) / cols;
        final pos = landing ? drag!.proxyTarget : drag?.proxy ?? Offset.zero;
        return Stack(
          key: _boardKey,
          clipBehavior: Clip.none,
          children: [
            Semantics(liveRegion: true, label: _announcement),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.row,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: t.cardEdge),
                boxShadow: [_sh(t.shadowStrong, 30, 60, -36)],
              ),
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final status in boardStages)
                    SizedBox(
                      key: ValueKey('board-column-$status'),
                      width: width,
                      child: _column(status, _inColumn(status).toList()),
                    ),
                ],
              ),
            ),
            if (drag != null)
              AnimatedPositioned(
                duration: _dur(landing && !calm, 280),
                curve: _landCurve,
                left: pos.dx,
                top: pos.dy,
                width: drag.dragW,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: landing ? 0 : 1),
                    duration: _dur(calm, landing ? 280 : 200),
                    curve: Curves.ease,
                    builder: (context, v, child) => Transform.rotate(
                      angle: 3 * math.pi / 180 * v,
                      child: Transform.scale(scale: 1 + .04 * v, child: child),
                    ),
                    child: AnimatedContainer(
                      duration: _dur(calm, 200),
                      curve: Curves.ease,
                      decoration: _cardBg(t, [dragShadow]),
                      padding: const EdgeInsets.all(8),
                      child: _cardContent(context, drag.row),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _column(String status, List<Map> rows) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final d = _drag;
    final phHere = d?.over == status;
    final over = phHere && d!.from != status;
    final others = rows.length - (d?.from == status ? 1 : 0);
    final phAt = phHere ? d!.overIdx.clamp(0, others) : -1;
    final fill = over
        ? Color.alphaBlend(_alpha(t.accent, .09), t.card)
        : _alpha(t.card, .55);
    final edge = over ? _alpha(t.accent, .45) : t.cardEdge;
    final ph = Padding(
      padding: _padBottom,
      child: AnimatedSize(
        duration: _dur(calm, 200),
        curve: _landCurve,
        child: SizedBox(
          height: d?.cardH ?? 0,
          child: CustomPaint(
            painter: _DashedPainter(_alpha(t.accent, .5)),
            child: Container(
              decoration: BoxDecoration(
                color: _alpha(t.accent, .06),
                borderRadius: _cardRadius,
              ),
            ),
          ),
        ),
      ),
    );
    final children = <Widget>[];
    var seen = 0;
    for (final row in rows) {
      if (_id(row) == d?.id) {
        children.add(_cardSlot(row, dragging: true));
        continue;
      }
      if (seen == phAt) children.add(ph);
      children.add(_cardSlot(row));
      seen++;
    }
    if (phAt == seen) children.add(ph);
    final count = others + (phHere ? 1 : 0);
    // same rows as the badge: the card being dragged doesn't count here
    final names = [
      for (final r in rows)
        if (_id(r) != d?.id) ?r['applicant_name'] as String?,
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${fieldLabel(status)}, $count',
      child: AnimatedContainer(
        key: _columnKeys.putIfAbsent(status, GlobalKey.new),
        duration: _dur(calm, 200),
        curve: Curves.ease,
        constraints: const BoxConstraints(minHeight: 260),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: _colRadius,
          border: Border.all(color: edge, width: over ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: _headerKeys.putIfAbsent(status, GlobalKey.new),
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    _dot(status, t),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        fieldLabel(status),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: _bold(13, t.textSub),
                      ),
                    ),
                    // narrow columns need the room for the title
                    if (names.isNotEmpty && box.maxWidth >= 220) ...[
                      AvatarStack(names: names, size: 24),
                      const SizedBox(width: 4),
                    ],
                    _CountBadge(
                      value: count,
                      pop: _popStatuses.contains(status),
                    ),
                  ],
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _cardSlot(Map row, {bool dragging = false}) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final id = _id(row), status = '${row['status']}';
    final moves = allowedMoves(status);
    final next = _nextStage[status];
    final ring =
        _focusedId == id && FocusManager.instance.highlightMode == .traditional;
    Widget card = Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key != _keyRight && key != _keyLeft) {
          return KeyEventResult.ignored;
        }
        if (key == _keyRight && next != null) _moveRow(row, next);
        return KeyEventResult.handled;
      },
      child: AnimatedContainer(
        key: _cardKeys.putIfAbsent(id, GlobalKey.new),
        duration: _dur(calm, 200),
        curve: Curves.ease,
        decoration: _cardBg(t, [
          if (ring) ...[_sh(t.accent, 0, 0, 4), _sh(t.card, 0, 0, 2)],
          _sh(t.shadowStrong, 2, 4, -2),
        ]),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => widget.onOpen(row),
            onFocusChange: (v) => setState(
              () =>
                  _focusedId = v ? id : (_focusedId == id ? null : _focusedId),
            ),
            borderRadius: _cardRadius,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: _cardContent(
                context,
                row,
                moves: moves,
                onMove: (n) => _moveRow(row, n),
              ),
            ),
          ),
        ),
      ),
    );
    if (moves.isNotEmpty) card = _draggable(row, card);
    return KeyedSubtree(
      key: ValueKey('board-card-$id'),
      child: Padding(
        padding: _padBottom,
        child: Offstage(
          offstage: dragging,
          child: Semantics(
            button: true,
            label: '${_name(row)}, ${fieldLabel(status)}',
            child: card,
          ),
        ),
      ),
    );
  }

  Widget _dot(String status, GlassTokens t) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(
      color: switch (status) {
        'applied' => t.textFaint,
        'under_review' => t.accent,
        'shortlisted' => StatusPalette.shortlistText,
        'interview' => StatusPalette.interviewText,
        'offer' => t.warning,
        'hired' => t.success,
        'rejected' => t.danger,
        _ => t.textFaint,
      },
      shape: .circle,
    ),
  );
}

class _Drag {
  _Drag(
    this.id,
    this.row,
    this.from,
    this.srcIdx,
    this.origin,
    Rect card,
    Offset pointer,
  ) : over = from,
      overIdx = srcIdx,
      cardH = card.height,
      dragW = card.width,
      grab = pointer - card.topLeft,
      proxy = origin,
      proxyTarget = origin;

  final String id, from;
  final Map row;
  final int srcIdx;
  final Offset origin, grab;
  final double cardH, dragW;
  String over;
  int overIdx;
  bool valid = false, landing = false;
  Offset proxy, proxyTarget;
}
