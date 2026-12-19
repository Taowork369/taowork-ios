import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'ui.dart';

/// 悬浮 Dock（Liquid Glass 功能层，与顶部导航胶囊共用同一套材质参数）。
/// 交互按 iOS 26/27 原生标签栏的手感实现：
/// - 选中胶囊连续跟手（不是一格格跳变），带轻微拉伸/回弹的果冻感；
/// - 越界时橡皮筋阻尼，松手用弹簧模拟归位（可带释放速度惯性）；
/// - 胶囊滑过哪个标签，该标签就连续放大/染色（透镜放大效果）；
/// - 经过标签中点时触发轻微触感反馈，点击仍保持 44pt 触控区与无障碍语义。
class GlassDock extends StatefulWidget {
  final int selected;
  final List<String> titles;
  final List<IconData> icons;
  final ValueChanged<int> onTap;

  const GlassDock({
    super.key,
    required this.selected,
    required this.titles,
    required this.icons,
    required this.onTap,
  });

  @override
  State<GlassDock> createState() => _GlassDockState();
}

class _GlassDockState extends State<GlassDock>
    with SingleTickerProviderStateMixin {
  static const double _pad = 4;
  static const double _rubberFactor = 0.22;

  late final AnimationController _spring;

  /// 胶囊中心当前所在的连续「槽位」（0 .. n-1，可越界表示橡皮筋拉伸）。
  double _slot = 0;

  /// 高亮标签（随胶囊中心平滑切换）。
  int _highlight = 0;

  bool _pointerDown = false;
  bool _dragActive = false;
  double _downX = 0;
  double _lastX = 0;
  int _lastTimeUs = 0;
  double _velocityX = 0;
  double _downSlot = 0;

  /// 胶囊宽度拉伸量（跟手速度越快拉得越长，松手回弹收缩）。
  double _stretch = 0;
  double _smoothedVelocity = 0;
  double _itemWidth = 1;
  int _lastSettledIndex = 0;

  @override
  void initState() {
    super.initState();
    _slot = widget.selected.toDouble();
    _highlight = widget.selected;
    _lastSettledIndex = widget.selected;
    _spring = AnimationController.unbounded(vsync: this, value: _slot)
      ..addListener(_onSpringTick);
  }

  @override
  void didUpdateWidget(covariant GlassDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != _lastSettledIndex && !_pointerDown) {
      _lastSettledIndex = widget.selected;
      _highlight = widget.selected;
      _settle(widget.selected.toDouble());
    }
  }

  @override
  void dispose() {
    _spring.removeListener(_onSpringTick);
    _spring.dispose();
    super.dispose();
  }

  void _onSpringTick() {
    if (!mounted) return;
    final value = _spring.value;
    final next = value.clamp(-0.35, widget.titles.length - 0.65).toDouble();
    setState(() {
      _slot = next;
      _stretch = _stretch * 0.82;
      if (_stretch < 0.05) _stretch = 0;
      _updateHighlight(notifyHaptic: !_pointerDown);
    });
  }

  double _rubber(double raw) {
    final hi = (widget.titles.length - 1).toDouble();
    if (raw < 0) return raw * _rubberFactor;
    if (raw > hi) return hi + (raw - hi) * _rubberFactor;
    return raw;
  }

  int _indexAt(double dx) {
    final n = widget.titles.length;
    if (n <= 0) return 0;
    final idx = ((dx - _pad) / _itemWidth).floor();
    return idx.clamp(0, n - 1).toInt();
  }

  void _updateHighlight({required bool notifyHaptic}) {
    final n = widget.titles.length;
    if (n == 0) return;
    final idx = _slot.round().clamp(0, n - 1).toInt();
    if (idx != _highlight) {
      _highlight = idx;
      if (notifyHaptic) HapticFeedback.selectionClick();
    }
  }

  void _settle(double target, {double velocity = 0}) {
    final spring = SpringDescription(
      mass: 0.85,
      stiffness: 340,
      damping: 25, // 阻尼比约 0.73：轻微过冲后回稳，果冻感但不拖沓
    );
    final simulation = SpringSimulation(
      spring,
      _slot,
      target,
      velocity.clamp(-9.0, 9.0),
    );
    _spring.animateWith(simulation);
  }

  void _selectIndex(int index) {
    final n = widget.titles.length;
    if (n == 0) return;
    final target = index.clamp(0, n - 1).toInt();
    _lastSettledIndex = target;
    _highlight = target;
    _stretch = 0;
    _settle(target.toDouble());
    if (target != widget.selected) widget.onTap(target);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (widget.titles.isEmpty) return;
    _spring.stop();
    _pointerDown = true;
    _dragActive = false;
    _downX = event.localPosition.dx;
    _lastX = _downX;
    _lastTimeUs = event.timeStamp.inMicroseconds;
    _velocityX = 0;
    _smoothedVelocity = 0;
    _downSlot = _slot;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointerDown || widget.titles.isEmpty) return;
    final x = event.localPosition.dx;
    final dxFromDown = x - _downX;
    if (!_dragActive) {
      if (dxFromDown.abs() < 6) return;
      _dragActive = true;
      _downSlot = _slot;
      _lastX = x;
      _lastTimeUs = event.timeStamp.inMicroseconds;
    }
    final dtUs = event.timeStamp.inMicroseconds - _lastTimeUs;
    if (dtUs > 500) {
      final instant = (x - _lastX) / (dtUs / 1000000.0);
      _velocityX = _velocityX * 0.35 + instant * 0.65;
      _smoothedVelocity = _smoothedVelocity * 0.55 + _velocityX * 0.45;
    }
    _lastX = x;
    _lastTimeUs = event.timeStamp.inMicroseconds;

    final rawTarget = _downSlot + dxFromDown / _itemWidth;
    final target = _rubber(rawTarget);
    // 轻微一阶平滑，避免高刷屏抖动，同时保持跟手。
    final nextSlot = _slot + (target - _slot) * 0.72;
    final stretchTarget = (_smoothedVelocity.abs() * 0.013)
        .clamp(0.0, 9.0)
        .toDouble();
    final nextStretch = _stretch + (stretchTarget - _stretch) * 0.35;
    setState(() {
      _slot = nextSlot;
      _stretch = nextStretch;
      _updateHighlight(notifyHaptic: true);
    });
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_pointerDown || widget.titles.isEmpty) return;
    _pointerDown = false;
    if (!_dragActive) {
      _selectIndex(_indexAt(event.localPosition.dx));
      return;
    }
    _dragActive = false;
    final n = widget.titles.length;
    final target = _slot.round().clamp(0, n - 1).toInt();
    final slotVelocity = _velocityX / _itemWidth;
    _lastSettledIndex = target;
    _highlight = target;
    _settle(target.toDouble(), velocity: slotVelocity);
    if (target != widget.selected) widget.onTap(target);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (!_pointerDown) return;
    _pointerDown = false;
    _dragActive = false;
    _highlight = widget.selected;
    _lastSettledIndex = widget.selected;
    _settle(widget.selected.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTokens.isDark(context);
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    final accent = AppTokens.accent(context);
    final idle = AppTokens.secondary(context);
    final n = widget.titles.length;

    return Container(
      margin: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottom),
      height: 56,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final width = constraints.maxWidth;
          final itemWidth = n <= 0 ? 1.0 : (width - _pad * 2) / n;
          _itemWidth = itemWidth;
          final basePillWidth = (itemWidth - 6)
              .clamp(0.0, double.infinity)
              .toDouble();
          final pillCenter = _pad + (_slot + 0.5) * itemWidth;
          final pillWidth = basePillWidth + _stretch;
          final pillLeft = pillCenter - pillWidth / 2;

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    // 与顶部胶囊同一套材质：顶部高光 + 底部染色填充。
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        (isDark ? const Color(0xFF1C1C1E) : Colors.white)
                            .withOpacity(isDark ? 0.08 : 0.05),
                        (isDark ? const Color(0xFF1C1C1E) : Colors.white)
                            .withOpacity(isDark ? 0.08 : 0.05),
                      ],
                    ),
                    border: Border.all(
                      color: AppTokens.glassBorder(context),
                      width: 0.5,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withOpacity(isDark ? 0.30 : 0.09),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      // 选中胶囊：连续位置 + 跟手拉伸，形状保持胶囊圆角。
                      Positioned(
                        left: pillLeft,
                        top: 4,
                        width: pillWidth,
                        height: 48,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              // 选中态胶囊对标 App Store：浅灰白/深灰清晰可见。
                              color: isDark
                                  ? const Color(0xFF474749)
                                  : const Color(0xFFEBEBF0),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: AppTokens.glassBorder(context),
                                width: 0.5,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withOpacity(
                                    isDark ? 0.22 : 0.08,
                                  ),
                                  blurRadius: 10,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _pad),
                        child: Row(
                          children: List<Widget>.generate(n, (int index) {
                            final itemCenter = _pad + (index + 0.5) * itemWidth;
                            final distance = (itemCenter - pillCenter).abs();
                            final rawT =
                                1 -
                                (distance / (itemWidth * 0.78))
                                    .clamp(0.0, 1.0)
                                    .toDouble();
                            // smoothstep：滑过时连续染色/放大，没有跳变。
                            final t = rawT * rawT * (3 - 2 * rawT);
                            final color = Color.lerp(idle, accent, t)!;
                            final scale = 1 + 0.09 * t;
                            return Expanded(
                              child: Semantics(
                                button: true,
                                selected: index == widget.selected,
                                label: widget.titles[index],
                                onTap: () => _selectIndex(index),
                                child: SizedBox(
                                  height: 56,
                                  child: Transform.scale(
                                    scale: scale,
                                    alignment: Alignment.center,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Icon(
                                          widget.icons[index],
                                          size: 21,
                                          color: color,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          widget.titles[index],
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 11,
                                            height: 1.1,
                                            fontWeight: t > 0.55
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: color,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
