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
    this.trail = 0,
    this.sparkle = 0,
    this.warm = false,
  });

  final Offset from;
  final Offset to;
  final double size;
  final double delay;
  final bool cool;
  /// 额外拖尾长度（流沙感），0 表示用默认短拖尾。
  final double trail;
  /// 闪烁相位：让银白粒子有明暗闪烁。
  final double sparkle;
  /// 微金暖色点缀（鸿蒙光效里有少量暖金光粒）。
  final bool warm;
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
    // 鸿蒙沉浸式光效：一条高密度「流沙光幕」从中心向四周环形扩散，
    // 文字笔画被光幕扫过时卷入其中、随波流动并消散；带银白/冷蓝/微金闪烁。
    final box = Rect.fromCircle(center: event.center, radius: event.radius);
    final maxR = event.radius;

    // 1) 文字笔画粒子：延迟由到圆心的距离决定（内圈先被扫到），卷入后向外飘散。
    for (final item in event.items) {
      for (final point in item.points) {
        final dx = point.dx - event.center.dx;
        final dy = point.dy - event.center.dy;
        final len = math.sqrt(dx * dx + dy * dy);
        final start = (len / maxR).clamp(0.0, 1.0) * 0.34;
        final angle = math.atan2(dy, dx) + (random.nextDouble() - 0.5) * 0.5;
        final endR = maxR * (0.86 + random.nextDouble() * 0.28);
        final target = event.center + Offset(math.cos(angle), math.sin(angle)) * endR;
        out.add(
          _Particle(
            from: point,
            to: target,
            size: 0.9 + random.nextDouble() * 1.5,
            delay: start,
            cool: random.nextDouble() > 0.3,
            trail: 5 + random.nextDouble() * 9,
            sparkle: random.nextDouble() * math.pi * 2,
            warm: random.nextDouble() > 0.93,
          ),
        );
      }
    }

    // 2) 高密度环形流沙光幕：多圈粒子，沿径向错峰外扩，形成液态金属抹除感。
    const rings = 7;
    const perRing = 64;
    for (var r = 0; r < rings; r++) {
      final ringBase = 0.34 + r * 0.085;
      for (var i = 0; i < perRing; i++) {
        final angle = i / perRing * math.pi * 2 + random.nextDouble() * 0.05;
        const jitter = 0.0;
        final startR = maxR * (ringBase - 0.06 + jitter);
        final endR = maxR * (ringBase + 0.22 + random.nextDouble() * 0.1);
        final unit = Offset(math.cos(angle), math.sin(angle));
        // 切向微量偏移，让光幕像水流一样旋转，而不是纯径向直线。
        final tangent = Offset(-unit.dy, unit.dx) * (random.nextDouble() - 0.5) * 14;
        final from = event.center + unit * startR + tangent;
        final to = event.center + unit * endR + tangent * 2.2;
        out.add(
          _Particle(
            from: from,
            to: to,
            size: 0.6 + random.nextDouble() * 1.4,
            delay: ringBase * 0.5 + random.nextDouble() * 0.06,
            cool: random.nextDouble() > 0.35,
            trail: 6 + random.nextDouble() * 10,
            sparkle: random.nextDouble() * math.pi * 2,
            warm: random.nextDouble() > 0.9,
          ),
        );
      }
    }
    // 用 box 仅用于保持边界语义，避免未使用变量告警。
    assert(box.width > 0 || box.height > 0);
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
        ? const Duration(milliseconds: 900)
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

  /// 鸿蒙沉浸式环形消散：波前从中心环形扩散，银白流沙卷走文字，
  /// 带发光光晕、涟漪与微金闪烁，扫过处文字逐点抹除。
  void _drawRingDissolve(Canvas canvas, _Runner runner) {
    final raw = runner.controller.value;
    const coolWhite = Color(0xFFF4F8FF);
    const paleBlue = Color(0xFFA9C8EA);
    const warmGold = Color(0xFFF0D9A8);
    final event = runner.event;
    final wave = Curves.easeOutCubic.transform(raw);
    final frontR = event.radius * wave;

    // 1) 发光波前：三层描边（外发光 / 主光环 / 高光核），随进度先亮后淡。
    final ringAlpha = math.sin(math.pi * raw).clamp(0.0, 1.0);
    if (ringAlpha > 0.01 && frontR > 2) {
      // 外发光：宽而模糊。
      canvas.drawCircle(
        event.center,
        frontR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..color = _alpha(coolWhite, ringAlpha * 0.12)
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, 7),
      );
      // 主光环。
      canvas.drawCircle(
        event.center,
        frontR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = _alpha(coolWhite, ringAlpha * 0.5),
      );
      // 高光核：略小的冷蓝细环，制造液态金属边缘。
      canvas.drawCircle(
        event.center,
        frontR * 0.985,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = _alpha(paleBlue, ringAlpha * 0.55),
      );
    }

    // 2) 文字本体：随波前到达后快速淡出（波前扫到哪，哪里的字就没）。
    for (final item in event.items) {
      final dx = item.anchor.dx - event.center.dx;
      final dy = item.anchor.dy - event.center.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final reached = (frontR / (dist + 1) * 1.8).clamp(0.0, 1.0);
      final ghostAlpha = 1 - Curves.easeInCubic.transform(reached);
      if (ghostAlpha <= 0.01) continue;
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
      canvas.save();
      canvas.translate(item.anchor.dx, item.anchor.dy);
      canvas.scale(1 - 0.06 * reached);
      painter.paint(canvas, Offset(-painter.width, -painter.height / 2));
      canvas.restore();
    }

    // 3) 流沙粒子：被波前卷起，带长拖尾、明暗闪烁、微金点缀。
    for (final particle in runner.particles) {
      final local = ((raw - particle.delay) / (1 - particle.delay))
          .clamp(0.0, 1.0)
          .toDouble();
      if (local <= 0) continue;
      final t = Curves.easeOutCubic.transform(local);
      final pos = Offset.lerp(particle.from, particle.to, t)!;
      final pulse = math.sin(math.pi * t).clamp(0.0, 1.0);
      // 闪烁：叠加时间相关的正弦，制造银沙明灭。
      final twinkle = 0.90 + 0.10 * math.sin(particle.sparkle + raw * 9);
      final alpha = (1 - t * 0.85) * (0.35 + 0.65 * pulse) * twinkle;
      if (alpha <= 0.02) continue;
      final base = particle.warm
          ? warmGold
          : (particle.cool ? paleBlue : coolWhite);

      final dx = particle.to.dx - particle.from.dx;
      final dy = particle.to.dy - particle.from.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      final trailLen = (particle.trail > 0 ? particle.trail : 5) * (1 - t * 0.35);
      if (len > 0.1 && trailLen > 0.6) {
        canvas.drawLine(
          pos,
          Offset(pos.dx - dx / len * trailLen, pos.dy - dy / len * trailLen),
          Paint()
            ..color = _alpha(base, alpha * 0.32)
            ..strokeWidth = 1.0
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      }
      // 亮核：稍大的柔光点 + 实心小点。
      canvas.drawCircle(
        pos,
        particle.size * 1.8,
        Paint()
          ..color = _alpha(base, alpha * 0.28)
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, 2.2),
      );
      canvas.drawCircle(pos, particle.size, Paint()..color = _alpha(base, alpha));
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

    // STARBUCKS 文字限制在绿色圆内：缩小字号/字距，下移到圆内安全区，
    // 并裁剪到圆内，杜绝文字超出背景（用户反馈的问题）。
    final label = TextPainter(
      text: TextSpan(
        text: 'STARBUCKS',
        style: TextStyle(
          fontSize: 7.6,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
          color: _alpha(cream, fade),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 56)),
    );
    label.paint(canvas, Offset(-label.width / 2, 34));
    canvas.restore(); // 结束文字裁剪（仍在印章 transform 内）
    canvas.restore(); // 结束印章 transform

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
