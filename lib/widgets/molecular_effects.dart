import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ui.dart';

/// 一段正在被清除/填入的文字及其在屏幕上的右端锚点（输入框数值右对齐）。
@immutable
class MoleculeText {
  const MoleculeText({
    required this.anchor,
    required this.text,
    required this.color,
    this.fontSize = 17,
  });

  final Offset anchor;
  final String text;
  final Color color;
  final double fontSize;
}

class _TextMolecule {
  const _TextMolecule({
    required this.points,
    required this.anchor,
    required this.text,
    required this.color,
    required this.fontSize,
  });

  final List<Offset> points;
  final Offset anchor;
  final String text;
  final Color color;
  final double fontSize;
}

enum _EffectKind { assemble, dissolve, ringDissolve, stamp }

class _EffectEvent {
  const _EffectEvent({
    required this.kind,
    required this.items,
    required this.color,
    required this.seed,
    this.center = Offset.zero,
    this.radius = 0,
  });

  final _EffectKind kind;
  final List<_TextMolecule> items;
  final Color color;
  final int seed;

  /// 环形消散的圆心/最大半径（全局坐标）。
  final Offset center;
  final double radius;
}

/// 全局入口：业务页只给出文字与锚点，像素级粒子采样在这里完成。
class AppEffects {
  AppEffects._();

  static final AppEffects instance = AppEffects._();

  final StreamController<_EffectEvent> _events =
      StreamController<_EffectEvent>.broadcast();
  final StreamController<String> _toasts = StreamController<String>.broadcast();

  int _seed = 0;

  Stream<_EffectEvent> get events => _events.stream;
  Stream<String> get toasts => _toasts.stream;

  void toast(String text) {
    if (text.isNotEmpty) _toasts.add(text);
  }

  bool get _motionAllowed {
    try {
      return !WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;
    } catch (_) {
      return true;
    }
  }

  /// 清除：粒子从真实笔画位置向外轻微飘散，数字本体同步上移缩小淡出。
  Future<void> dissolveText(Iterable<MoleculeText> specs) async {
    if (!_motionAllowed) return;
    final items = await _sample(specs);
    if (items.isEmpty) return;
    _events.add(
      _EffectEvent(
        kind: _EffectKind.dissolve,
        items: items,
        color: AppTokens.blueInk,
        seed: ++_seed,
      ),
    );
  }

  /// 环形消散：文字笔画被拉成一圈冷白/淡蓝粒子波，像通知被清除时的光环。
  /// [bounds] 传被清区域的全局矩形；不传时按文字锚点自动推算。
  Future<void> ringDissolve(
    Iterable<MoleculeText> specs, {
    Rect? bounds,
  }) async {
    if (!_motionAllowed) return;
    final items = await _sample(specs);
    if (items.isEmpty) return;
    final box = bounds ?? _boundsOf(items);
    final radius = math.max(90.0, math.max(box.width, box.height) / 2 + 26);
    _events.add(
      _EffectEvent(
        kind: _EffectKind.ringDissolve,
        items: items,
        color: AppTokens.blueInk,
        seed: ++_seed,
        center: box.center,
        radius: radius,
      ),
    );
  }

  Rect _boundsOf(List<_TextMolecule> items) {
    var left = double.infinity;
    var top = double.infinity;
    var right = -double.infinity;
    var bottom = -double.infinity;
    for (final item in items) {
      left = math.min(left, item.anchor.dx - 120);
      top = math.min(top, item.anchor.dy - 24);
      right = math.max(right, item.anchor.dx + 24);
      bottom = math.max(bottom, item.anchor.dy + 24);
    }
    if (!left.isFinite || !right.isFinite) {
      return Rect.fromLTWH(0, 0, 200, 60);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// 填入：与清除完全相反的合成过程。
  Future<void> assembleText(Iterable<MoleculeText> specs) async {
    if (!_motionAllowed) return;
    final items = await _sample(specs);
    if (items.isEmpty) return;
    _events.add(
      _EffectEvent(
        kind: _EffectKind.assemble,
        items: items,
        color: AppTokens.blueInk,
        seed: ++_seed,
      ),
    );
  }

  /// 星巴克印章：高级圆形徽章，粒子收束后停留约 0.8 秒再淡出。
  void stamp(Color color) {
    if (!_motionAllowed) return;
    _events.add(
      _EffectEvent(
        kind: _EffectKind.stamp,
        items: const <_TextMolecule>[],
        color: color,
        seed: ++_seed,
      ),
    );
  }

  Future<List<_TextMolecule>> _sample(Iterable<MoleculeText> specs) async {
    final out = <_TextMolecule>[];
    for (final spec in specs) {
      final text = spec.text.trim();
      if (text.isEmpty) continue;
      var points = await _sampleGlyphPixels(text, spec.fontSize, spec.color);
      if (points.isEmpty) {
        // 异步采样失败时的退化方案：沿文字基线给一排点，视觉仍然连贯。
        final count = math.min(text.length * 4, 32);
        points = List<Offset>.generate(
          count,
          (i) => Offset(-i * 3.0, 0),
          growable: false,
        );
      }
      out.add(
        _TextMolecule(
          points: points
              .map((p) => Offset(spec.anchor.dx + p.dx, spec.anchor.dy + p.dy))
              .toList(),
          anchor: spec.anchor,
          text: text,
          color: spec.color,
          fontSize: spec.fontSize,
        ),
      );
    }
    return out;
  }

  /// 把文字画到离屏画布，读取 alpha 通道得到笔画像素坐标。
  /// 返回相对「文字右端中点」的偏移，直接加锚点即为屏幕坐标。
  Future<List<Offset>> _sampleGlyphPixels(
    String text,
    double fontSize,
    Color color,
  ) async {
    try {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
            color: color,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = painter.width.ceil();
      final h = painter.height.ceil();
      if (w <= 0 || h <= 0) return const <Offset>[];

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, Offset.zero);
      final image = await recorder.endRecording().toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (data == null) return const <Offset>[];

      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final random = math.Random(text.hashCode ^ (fontSize * 100).toInt());
      final points = <Offset>[];
      const step = 2;
      for (var y = 0; y < h; y += step) {
        for (var x = 0; x < w; x += step) {
          final alpha = bytes[(y * w + x) * 4 + 3];
          if (alpha > 110 && random.nextDouble() < 0.52) {
            points.add(
              Offset(
                x + random.nextDouble() * 1.4 - w,
                y + random.nextDouble() * 1.4 - h / 2,
              ),
            );
          }
        }
      }
      if (points.length > 90) {
        final stride = points.length / 90;
        final capped = <Offset>[];
        for (var i = 0; i < 90; i++) {
          capped.add(points[(i * stride).floor()]);
        }
        return capped;
      }
      return points;
    } catch (_) {
      return const <Offset>[];
    }
  }
}

class _Particle {
  const _Particle({
    required this.from,
    required this.to,
    required this.size,
    required this.delay,
    required this.cool,
  });

  final Offset from;
  final Offset to;
  final double size;
  final double delay;
  final bool cool;
}

class _Runner {
  _Runner(this.event, this.controller, math.Random random)
    : particles = _build(event, random);

  final _EffectEvent event;
  final AnimationController controller;
  final List<_Particle> particles;
}

List<_Particle> _build(_EffectEvent event, math.Random random) {
  final out = <_Particle>[];
  if (event.kind == _EffectKind.stamp) {
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final radius = i.isEven ? 34.0 : 14.0;
      final to = Offset(math.cos(angle) * radius, math.sin(angle) * radius - 4);
      final from = Offset(math.cos(angle) * 150, math.sin(angle) * 150);
      out.add(
        _Particle(
          from: from,
          to: to,
          size: 1.4,
          delay: random.nextDouble() * 0.1,
          cool: false,
        ),
      );
    }
    return out;
  }

  if (event.kind == _EffectKind.ringDissolve) {
    // 先让真实笔画向圆环波前汇聚，再补一圈高密度光粒，形成“整块内容被光环吞掉”的观感。
    for (final item in event.items) {
      for (final point in item.points) {
        final delta = point - event.center;
        final len = delta.distance;
        final unit = len > 0.5 ? delta / len : const Offset(1, 0);
        final jitter = random.nextDouble() * 0.18 - 0.09;
        final angle = math.atan2(unit.dy, unit.dx) + jitter;
        final target =
            event.center +
            Offset(
              math.cos(angle) * event.radius,
              math.sin(angle) * event.radius,
            );
        out.add(
          _Particle(
            from: point,
            to: target,
            size: 0.8 + random.nextDouble() * 1.3,
            delay: random.nextDouble() * 0.08,
            cool: random.nextDouble() > 0.28,
          ),
        );
      }
    }
    const ringCount = 96;
    for (var i = 0; i < ringCount; i++) {
      final angle = i / ringCount * math.pi * 2 + random.nextDouble() * 0.04;
      final inner = event.radius * (0.18 + random.nextDouble() * 0.18);
      final outer = event.radius * (0.94 + random.nextDouble() * 0.12);
      final unit = Offset(math.cos(angle), math.sin(angle));
      out.add(
        _Particle(
          from: event.center + unit * inner,
          to: event.center + unit * outer,
          size: 0.6 + random.nextDouble() * 1.1,
          delay: 0.04 + random.nextDouble() * 0.16,
          cool: random.nextDouble() > 0.4,
        ),
      );
    }
    return out;
  }

  for (final item in event.items) {
    for (final point in item.points) {
      final delta = point - item.anchor;
      final len = delta.distance;
      final unit = len > 0.5 ? delta / len : const Offset(1, 0);
      final drift = 4 + random.nextDouble() * 11;
      final outward = unit * drift + Offset(0, -(2 + random.nextDouble() * 5));
      final from = event.kind == _EffectKind.dissolve ? point : point + outward;
      final to = event.kind == _EffectKind.dissolve ? point + outward : point;
      out.add(
        _Particle(
          from: from,
          to: to,
          size: 0.7 + random.nextDouble() * 1.1,
          delay: random.nextDouble() * 0.12,
          cool: random.nextDouble() > 0.35,
        ),
      );
    }
  }
  return out;
}

/// 粒子层放在页面 Stack 最上方，IgnorePointer 不拦截任何交互。
class MolecularEffectHost extends StatefulWidget {
  const MolecularEffectHost({super.key});

  @override
  State<MolecularEffectHost> createState() => _MolecularEffectHostState();
}

class _MolecularEffectHostState extends State<MolecularEffectHost>
    with TickerProviderStateMixin {
  final List<_Runner> _runners = <_Runner>[];
  StreamSubscription<_EffectEvent>? _sub;
  StreamSubscription<String>? _toastSub;
  Timer? _toastHide;
  Timer? _toastClear;
  String? _toast;
  bool _toastVisible = false;

  @override
  void initState() {
    super.initState();
    _sub = AppEffects.instance.events.listen(_onEvent);
    _toastSub = AppEffects.instance.toasts.listen(showToast);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _toastSub?.cancel();
    _toastHide?.cancel();
    _toastClear?.cancel();
    for (final runner in _runners) {
      runner.controller.dispose();
    }
    _runners.clear();
    super.dispose();
  }

  void _onEvent(_EffectEvent event) {
    if (!mounted) return;
    final duration = event.kind == _EffectKind.stamp
        ? const Duration(milliseconds: 1500)
        : event.kind == _EffectKind.ringDissolve
        ? const Duration(milliseconds: 540)
        : const Duration(milliseconds: 400);
    final controller = AnimationController(vsync: this, duration: duration);
    final runner = _Runner(event, controller, math.Random(event.seed));
    controller.addListener(() {
      if (mounted) setState(() {});
    });
    controller.addStatusListener((AnimationStatus status) {
      if (status != AnimationStatus.completed) return;
      if (mounted) setState(() => _runners.removeWhere((r) => r == runner));
      controller.dispose();
    });
    _runners.add(runner);
    unawaited(controller.forward(from: 0));
  }

  void showToast(String text) {
    if (!mounted) return;
    _toastHide?.cancel();
    _toastClear?.cancel();
    setState(() {
      _toast = text;
      _toastVisible = true;
    });
    _toastHide = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _toastVisible = false);
    });
    _toastClear = Timer(const Duration(milliseconds: 1900), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).viewPadding.top + 72;
    return IgnorePointer(
      child: Stack(
        children: <Widget>[
          if (_runners.isNotEmpty)
            Positioned.fill(
              child: CustomPaint(
                painter: _MolecularPainter(
                  runners: List<_Runner>.unmodifiable(_runners),
                  isDark: Theme.of(context).brightness == Brightness.dark,
                ),
              ),
            ),
          if (_toast != null)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              top: _toastVisible ? top : top - 10,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: _toastVisible ? 1 : 0,
                child: Center(child: _toastPill(context, _toast!)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toastPill(BuildContext context, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFF1D1D1F),
        borderRadius: BorderRadius.circular(18),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withOpacity(0.14),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: isDark ? const Color(0xFFF5F5F7) : const Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}

Color _alpha(Color color, double value) =>
    color.withOpacity(value.clamp(0.0, 1.0));

class _MolecularPainter extends CustomPainter {
  const _MolecularPainter({required this.runners, required this.isDark});

  final List<_Runner> runners;
  final bool isDark;

  @override
  bool shouldRepaint(covariant _MolecularPainter oldDelegate) => true;

  @override
  void paint(Canvas canvas, Size size) {
    for (final runner in runners) {
      switch (runner.event.kind) {
        case _EffectKind.assemble:
          _drawTextEffect(canvas, runner, assemble: true);
          break;
        case _EffectKind.dissolve:
          _drawTextEffect(canvas, runner, assemble: false);
          break;
        case _EffectKind.ringDissolve:
          _drawRingDissolve(canvas, runner);
          break;
        case _EffectKind.stamp:
          _drawStamp(canvas, runner, size);
          break;
      }
    }
  }

  void _drawTextEffect(
    Canvas canvas,
    _Runner runner, {
    required bool assemble,
  }) {
    final raw = runner.controller.value;
    const coolWhite = Color(0xFFEAF3FF);
    const paleBlue = Color(0xFF9FC2E6);

    for (final item in runner.event.items) {
      final ghostT = Curves.easeOutQuad.transform(raw);
      final opacity = assemble
          ? Curves.easeInQuad.transform((raw / 0.75).clamp(0.0, 1.0))
          : 1 - Curves.easeInQuad.transform(raw);
      if (opacity > 0.01) {
        final painter = TextPainter(
          text: TextSpan(
            text: item.text,
            style: TextStyle(
              fontSize: item.fontSize,
              fontWeight: FontWeight.w500,
              color: _alpha(item.color, opacity),
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final scale = assemble ? 0.96 + 0.04 * ghostT : 1 - 0.09 * ghostT;
        final dy = assemble ? 3 * (1 - ghostT) : -4 * ghostT;
        canvas.save();
        canvas.translate(item.anchor.dx, item.anchor.dy + dy);
        canvas.scale(scale);
        painter.paint(canvas, Offset(-painter.width, -painter.height / 2));
        canvas.restore();
      }
    }

    for (final particle in runner.particles) {
      final local = ((raw - particle.delay) / (1 - particle.delay))
          .clamp(0.0, 1.0)
          .toDouble();
      final t = Curves.easeOutQuad.transform(local);
      final pos = Offset.lerp(particle.from, particle.to, t)!;
      final alpha = assemble ? t * (1 - t * 0.35) : (1 - t) * 0.92;
      if (alpha <= 0.02) continue;
      final base = particle.cool ? paleBlue : coolWhite;
      final color = _alpha(base, alpha);

      final trail = (assemble ? t : 1 - t) * 5;
      if (trail > 0.6) {
        final dx = particle.to.dx - particle.from.dx;
        final dy = particle.to.dy - particle.from.dy;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len > 0.1) {
          final ux = dx / len;
          final uy = dy / len;
          canvas.drawLine(
            pos,
            Offset(pos.dx - ux * trail, pos.dy - uy * trail),
            Paint()
              ..color = _alpha(base, alpha * 0.3)
              ..strokeWidth = 0.8
              ..style = PaintingStyle.stroke,
          );
        }
      }
      canvas.drawCircle(pos, particle.size, Paint()..color = color);
    }
  }

  /// 环形消散：一圈冷白光粒从内容边缘向外扩散，文字向圆心收缩后被吃掉。
  void _drawRingDissolve(Canvas canvas, _Runner runner) {
    final raw = runner.controller.value;
    const coolWhite = Color(0xFFEAF3FF);
    const paleBlue = Color(0xFF9FC2E6);
    final event = runner.event;
    final wave = Curves.easeOutCubic.transform(raw);

    // 极淡的波前细环，只作为光粒的轨迹提示，不画成实心圆。
    final ringAlpha = 0.18 * math.sin(math.pi * raw).clamp(0.0, 1.0);
    if (ringAlpha > 0.01) {
      canvas.drawCircle(
        event.center,
        event.radius * wave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = _alpha(coolWhite, ringAlpha),
      );
    }

    // 文字本体快速向圆心收缩并淡出，避免与粒子重影。
    final ghostT = Curves.easeInCubic.transform((raw / 0.62).clamp(0.0, 1.0));
    final ghostAlpha = 1 - ghostT;
    for (final item in event.items) {
      if (ghostAlpha <= 0.01) break;
      final painter = TextPainter(
        text: TextSpan(
          text: item.text,
          style: TextStyle(
            fontSize: item.fontSize,
            fontWeight: FontWeight.w500,
            color: _alpha(item.color, ghostAlpha),
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final shift = Offset.lerp(item.anchor, event.center, ghostT * 0.42)!;
      canvas.save();
      canvas.translate(shift.dx, shift.dy);
      canvas.scale(1 - 0.10 * ghostT);
      painter.paint(canvas, Offset(-painter.width, -painter.height / 2));
      canvas.restore();
    }

    // 粒子沿径向飞向波前，带短拖尾，尾段快速衰减。
    for (final particle in runner.particles) {
      final local = ((raw - particle.delay) / (1 - particle.delay))
          .clamp(0.0, 1.0)
          .toDouble();
      if (local <= 0) continue;
      final t = Curves.easeOutCubic.transform(local);
      final pos = Offset.lerp(particle.from, particle.to, t)!;
      final pulse = math.sin(math.pi * t).clamp(0.0, 1.0);
      final alpha = (1 - t) * (0.38 + 0.62 * pulse);
      if (alpha <= 0.02) continue;
      final base = particle.cool ? paleBlue : coolWhite;

      final dx = particle.to.dx - particle.from.dx;
      final dy = particle.to.dy - particle.from.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len > 0.1) {
        final trail = (2.5 + 5.5 * pulse) * (1 - t * 0.4);
        canvas.drawLine(
          pos,
          Offset(pos.dx - dx / len * trail, pos.dy - dy / len * trail),
          Paint()
            ..color = _alpha(base, alpha * 0.34)
            ..strokeWidth = 0.9
            ..style = PaintingStyle.stroke,
        );
      }
      canvas.drawCircle(
        pos,
        particle.size,
        Paint()..color = _alpha(base, alpha),
      );
    }
  }

  void _drawStamp(Canvas canvas, _Runner runner, Size size) {
    final raw = runner.controller.value;
    final center = size.center(Offset.zero);
    final form = Curves.easeOutBack.transform((raw / 0.36).clamp(0.0, 1.0));
    final fade = raw <= 0.87 ? 1.0 : 1 - ((raw - 0.87) / 0.13).clamp(0.0, 1.0);
    final green = runner.event.color;
    final cream = const Color(0xFFF7F3EA);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(form.clamp(0.1, 1.0));
    canvas.drawCircle(
      Offset.zero,
      68,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.2,
          colors: <Color>[
            _alpha(Color.lerp(green, Colors.white, 0.18)!, 0.94 * fade),
            _alpha(green, 0.96 * fade),
            _alpha(Color.lerp(green, Colors.black, 0.22)!, 0.96 * fade),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: 68)),
    );
    canvas.drawCircle(
      Offset.zero,
      63,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = _alpha(cream, 0.9 * fade),
    );
    canvas.drawCircle(
      Offset.zero,
      58,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = _alpha(cream, 0.5 * fade),
    );

    canvas.drawPath(
      _starPath(Offset.zero, 36, 15, -5),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            _alpha(cream, fade),
            _alpha(const Color(0xFFD9E3D6), fade),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: 40)),
    );
    canvas.drawPath(
      _starPath(Offset.zero, 30, 12.5, -5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = _alpha(green.withOpacity(0.55), fade),
    );

    final label = TextPainter(
      text: TextSpan(
        text: 'STARBUCKS',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 2.4,
          color: _alpha(cream, fade),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(-label.width / 2, 40));
    canvas.restore();

    if (raw < 0.5) {
      for (final particle in runner.particles) {
        final t = Curves.easeOutCubic.transform((raw / 0.42).clamp(0.0, 1.0));
        final pos = center + Offset.lerp(particle.from, particle.to, t)!;
        canvas.drawCircle(
          pos,
          particle.size,
          Paint()..color = _alpha(cream, (1 - raw / 0.5) * 0.75),
        );
      }
    }
  }

  Path _starPath(Offset center, double outer, double inner, double offsetY) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final radius = i.isEven ? outer : inner;
      final point =
          center +
          Offset(math.cos(angle) * radius, math.sin(angle) * radius + offsetY);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }
}
