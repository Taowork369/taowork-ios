import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 设计 token：iOS 27 / Liquid Glass 语义色板。
/// 内容层用系统分组背景与标准材质，功能层（导航、Dock、弹层、底部操作条）用玻璃。
/// 对比度按 Apple HIG：正文 ≥4.5:1；白字配 #0071EC 为 4.59:1。
class AppTokens {
  static const double radiusSmall = 10;
  static const double radiusCard = 16;
  static const double radiusControl = 12;
  static const double radiusPill = 999;

  /// 系统蓝的填充变体：比 #007AFF 略深，使白字达到 4.5:1。
  static const Color blue = Color(0xFF0071EC);
  static const Color darkBlue = Color(0xFF0071EC);

  /// 浅底上的蓝色文字（#E8F1FF 上 5.74:1）；深底上的亮蓝文字。
  static const Color blueInk = Color(0xFF005BBB);
  static const Color darkBlueInk = Color(0xFF8FC4FF);

  static const Color danger = Color(0xFFC0392B);
  /// 深色底上的危险色文字（#FF6961 on #1C1C1E ≈ 6.0:1），浅色底用 danger。
  static const Color darkDanger = Color(0xFFFF6961);
  static const Color green = Color(0xFF1E7E34);
  static const Color darkGreen = Color(0xFF30D158);

  static const Color lightBackground = Color(0xFFF2F2F7);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color darkBackground = Color(0xFF000000);
  static const Color darkSurface = Color(0xFF1C1C1E);

  static const Color lightText = Color(0xFF1D1D1F);
  static const Color lightSecondary = Color(0xFF6E6E73);
  static const Color darkText = Color(0xFFF5F5F7);
  static const Color darkSecondary = Color(0xFFAEAEB2);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color accent(BuildContext context) =>
      isDark(context) ? darkBlue : blue;

  /// 浅底（accentSoft / softFill）上的强调色文字。
  static Color accentInk(BuildContext context) =>
      isDark(context) ? darkBlueInk : blueInk;

  static Color statusGreen(BuildContext context) =>
      isDark(context) ? darkGreen : green;

  /// 危险色文字/图标：浅底用深红，深底用亮红，均满足 4.5:1。
  static Color dangerInk(BuildContext context) =>
      isDark(context) ? darkDanger : danger;

  static Color primaryText(BuildContext context) =>
      isDark(context) ? darkText : lightText;

  static Color secondary(BuildContext context) =>
      isDark(context) ? darkSecondary : lightSecondary;

  /// 发丝线：iOS 分组列表分隔线。
  static Color hairline(BuildContext context) =>
      isDark(context) ? const Color(0x1AFFFFFF) : const Color(0x121D1D1F);

  /// 内容层的次级填充（按钮底、标签底），不透明。
  static Color softFill(BuildContext context) =>
      isDark(context) ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);

  /// 选中/强调的浅底。
  static Color accentSoft(BuildContext context) =>
      isDark(context) ? const Color(0xFF10233B) : const Color(0xFFE8F1FF);

  /// 功能层玻璃填充：Regular 变体约 60–80% 填充，深色取黑、浅色取白。
  static Color glassFill(BuildContext context, {double opacity = 0.76}) =>
      isDark(context)
      ? Color(0xFF1C1C1E).withOpacity(opacity)
      : Colors.white.withOpacity(opacity);

  /// 玻璃镜面描边：浅色偏白、深色 14% 白。
  static Color glassBorder(BuildContext context) =>
      isDark(context) ? const Color(0x24FFFFFF) : const Color(0xB3FFFFFF);

  /// 页面内容顶部安全距离：状态栏 + 52pt 玻璃导航胶囊 + 12pt 间距。
  /// 用 viewPadding 而不是 padding，避免 Scaffold 移除顶部内边距后胶囊贴到状态栏上。
  static double topContentPadding(BuildContext context) =>
      MediaQuery.of(context).viewPadding.top + 72;

  /// 页面内容底部安全距离：Dock 64pt + 12pt 外边距 + 20pt 间距 + 底部安全区，
  /// 保证列表滚到底部时最后一个按钮不被悬浮 Dock 遮挡。
  static double bottomContentPadding(BuildContext context) =>
      MediaQuery.of(context).viewPadding.bottom + 96;
}

/// 功能层玻璃表面：导航胶囊、Dock、底部操作条、弹层共用。
/// 模糊与填充模拟 iOS 27 Regular Liquid Glass；原生 iOS 上导航/Dock 会替换为
/// 真正的 UIGlassEffect 平台视图，这里是跨端近似与无障碍回退。
class AppGlassSurface extends StatelessWidget {
  final Widget child;
  final double blur;
  final double opacity;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool prominent;

  const AppGlassSurface({
    super.key,
    required this.child,
    this.blur = 24,
    this.opacity = 0.76,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding = EdgeInsets.zero,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTokens.isDark(context);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                AppTokens.glassFill(context, opacity: opacity + 0.06),
                AppTokens.glassFill(context, opacity: opacity),
              ],
            ),
            borderRadius: borderRadius,
            border: Border.all(
              color: AppTokens.glassBorder(context),
              width: 0.5,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.30 : 0.10),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// 统一的页面大标题 + 说明（对应 iOS 大标题 34pt Bold）。
class PageHeading extends StatelessWidget {
  final String title;
  final String? subtitle;

  const PageHeading({super.key, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              height: 1.12,
              color: AppTokens.primaryText(context),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitle!,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: AppTokens.secondary(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 内容面板：iOS 标准材质（比功能层玻璃更薄），圆角 16、发丝描边。
/// 同类内容进同一张面板，避免碎片卡片墙。
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return AppGlassSurface(
      blur: 10,
      opacity: AppTokens.isDark(context) ? 0.82 : 0.90,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      padding: padding,
      child: SizedBox(width: double.infinity, child: child),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? trailing;

  const SectionTitle({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: AppTokens.secondary(context),
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 12,
                color: AppTokens.secondary(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分段控制：内容层控件，用实色（不用玻璃，符合 Two layers 规则）。
/// 支持像 iOS 原生分段控件一样按住并左右拖动，选中块跟手滑动、松手生效。
class AppSegmented<T> extends StatefulWidget {
  final List<T> values;
  final List<String> labels;
  final T groupValue;
  final ValueChanged<T> onChanged;
  final double height;

  const AppSegmented({
    super.key,
    required this.values,
    required this.labels,
    required this.groupValue,
    required this.onChanged,
    this.height = 36,
  }) : assert(values.length == labels.length);

  @override
  State<AppSegmented<T>> createState() => _AppSegmentedState<T>();
}

class _AppSegmentedState<T> extends State<AppSegmented<T>> {
  /// 拖动中的连续像素偏移；为 null 表示静止在选中格。用连续值让白色指示块跟手。
  double? _dragLeft;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTokens.isDark(context);
    final n = widget.values.length;
    final selectedIndex = widget.values.indexOf(widget.groupValue);
    final safeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    if (n == 0) return SizedBox(height: widget.height);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final itemWidth = (constraints.maxWidth - 4) / n;
        final restingLeft = safeIndex * itemWidth;
        final indicatorLeft = _dragLeft ?? restingLeft;
        // 指示块中心落在哪一格，用于文字加粗。
        final activeIndex = itemWidth <= 0
            ? safeIndex
            : ((indicatorLeft + itemWidth / 2) / itemWidth)
                .floor()
                .clamp(0, n - 1)
                .toInt();

        int indexAt(double dx) {
          if (itemWidth <= 0) return 0;
          return ((dx - 2) / itemWidth).floor().clamp(0, n - 1).toInt();
        }

        double leftAt(double dx) {
          // 指示块中心连续跟随手指，不再吸附到整格中心——拖动全程跟手、不跳格。
          return (dx - 2 - itemWidth / 2).clamp(0.0, (n - 1) * itemWidth);
        }

        void commit(int idx) {
          setState(() => _dragLeft = null);
          if (idx != selectedIndex) widget.onChanged(widget.values[idx]);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails d) =>
              setState(() => _dragLeft = leftAt(d.localPosition.dx)),
          onTapUp: (TapUpDetails d) => commit(indexAt(d.localPosition.dx)),
          onTapCancel: () {
            if (_dragLeft != null) setState(() => _dragLeft = null);
          },
          onHorizontalDragStart: (DragStartDetails d) =>
              setState(() => _dragLeft = leftAt(d.localPosition.dx)),
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              setState(() => _dragLeft = leftAt(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => commit(activeIndex),
          onHorizontalDragCancel: () {
            if (_dragLeft != null) setState(() => _dragLeft = null);
          },
          child: Container(
            height: widget.height,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE9E9EB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Stack(
              children: <Widget>[
                AnimatedPositioned(
                  // 拖动中用 0ms 让指示块逐帧紧贴手指（无补间滞后），松手才用 200ms 归位。
                  duration: Duration(milliseconds: _dragLeft != null ? 0 : 200),
                  curve: Curves.easeOut,
                  left: indicatorLeft,
                  top: 0,
                  bottom: 0,
                  width: itemWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF545458) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.30 : 0.08),
                          blurRadius: 6,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: List<Widget>.generate(n, (int index) {
                    final selected = index == activeIndex;
                    return Expanded(
                      child: Semantics(
                        button: true,
                        selected: selected,
                        onTap: () => widget.onChanged(widget.values[index]),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeOut,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: AppTokens.primaryText(context),
                            ),
                            child: Text(
                              widget.labels[index],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 按压回弹：0.96 + 130ms easeOut，只动画 transform。
/// 仿 iOS 原生按钮：按下立即反馈，按住拖出/滚动取消时不触发点击。
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down == value || !mounted) return;
    setState(() => _down = value);
  }

  /// 像 UIKit 控件一样：按住后手指滑出取消高亮，滑回重新高亮，松手在内部才触发点击。
  void _syncInside(Offset globalPosition) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final local = box.globalToLocal(globalPosition);
    final inside =
        local.dx >= 0 &&
        local.dy >= 0 &&
        local.dx <= box.size.width &&
        local.dy <= box.size.height;
    _set(inside);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: enabled
          ? (PointerDownEvent e) {
              _set(true);
            }
          : null,
      onPointerMove: enabled
          ? (PointerMoveEvent e) => _syncInside(e.position)
          : null,
      onPointerUp: enabled ? (_) => _set(false) : null,
      onPointerCancel: enabled ? (_) => _set(false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapCancel: enabled ? () => _set(false) : null,
        child: AnimatedScale(
          scale: _down ? widget.pressedScale : 1,
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 主操作按钮：填充强调色（色只在背景，白字 17pt semibold），全视图最多 1~2 个。
class AppPrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool destructive;

  const AppPrimaryButton({
    super.key,
    required this.text,
    this.onPressed,
    this.icon,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final base = destructive ? AppTokens.danger : AppTokens.accent(context);
    final bg = enabled ? base : base.withOpacity(0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 19, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: enabled
                        ? Colors.white
                        : Colors.white.withOpacity(0.75),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 次级按钮：不透明浅灰底，保持 15~16pt 可读字号。
class AppSecondaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool active;
  final bool compact;

  const AppSecondaryButton({
    super.key,
    required this.text,
    this.onPressed,
    this.icon,
    this.active = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bg = active
        ? AppTokens.accentSoft(context)
        : AppTokens.softFill(context);
    final fg = active
        ? AppTokens.accentInk(context)
        : AppTokens.primaryText(context);
    final color = enabled ? fg : fg.withOpacity(0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        onTap: onPressed,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 44 : 50),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 10,
            vertical: compact ? 8 : 10,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(compact ? 12 : 14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: compact ? 17 : 19, color: color),
                SizedBox(width: compact ? 4 : 6),
              ],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 15 : 16,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 表单输入行：左侧标签 15pt，右侧数值右对齐 17pt 等宽数字，
/// 行高 ≥52pt，聚焦时标签与底线变强调色（替代 Material 灰框 TextField）。
class FieldRow extends StatefulWidget {
  final String label;
  final String? hint;
  final String? suffix;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool numeric;
  final bool showDivider;
  final TextAlign textAlign;
  final ValueChanged<bool>? onFocusChange;

  const FieldRow({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.numeric = true,
    this.showDivider = true,
    this.textAlign = TextAlign.right,
    this.onFocusChange,
  });

  @override
  State<FieldRow> createState() => _FieldRowState();
}

class _FieldRowState extends State<FieldRow> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    setState(() {});
    widget.onFocusChange?.call(_focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focusNode.hasFocus;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: widget.showDivider || focused
            ? Border(
                bottom: BorderSide(
                  color: focused
                      ? AppTokens.accent(context)
                      : AppTokens.hairline(context),
                  width: focused ? 1.2 : 0.5,
                ),
              )
            : null,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 5,
            child: Text(
              widget.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                letterSpacing: -0.1,
                fontWeight: focused ? FontWeight.w500 : FontWeight.w400,
                color: focused
                    ? AppTokens.accentInk(context)
                    : AppTokens.primaryText(context),
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              onChanged: widget.onChanged,
              onSubmitted: (String value) {
                widget.onSubmitted?.call(value);
                _focusNode.unfocus();
              },
              keyboardType: widget.numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              textAlign: widget.textAlign,
              textInputAction: TextInputAction.done,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.2,
                color: AppTokens.primaryText(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
              cursorColor: AppTokens.accent(context),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 13),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: widget.hint,
                hintStyle: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: AppTokens.secondary(context),
                ),
                suffixText: widget.suffix,
                suffixStyle: TextStyle(
                  fontSize: 14,
                  color: AppTokens.secondary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 只读数据行：标签左、数值右（等宽数字）。
class StatRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;
  final bool showDivider;

  const StatRow({
    super.key,
    required this.label,
    required this.value,
    this.emphasize = false,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final text = value.trim().isEmpty ? '—' : value.trim();
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: showDivider
            ? Border(
                bottom: BorderSide(
                  color: AppTokens.hairline(context),
                  width: 0.5,
                ),
              )
            : null,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                color: AppTokens.primaryText(context),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 17,
                fontWeight: emphasize ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: -0.2,
                color: emphasize
                    ? AppTokens.accentInk(context)
                    : AppTokens.primaryText(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 通用信息行：标题 + 可选副标题 + 右侧文本或自定义控件。
class InfoRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? trailing;
  final Widget? trailingWidget;
  final bool emphasizeTrailing;
  final bool showDivider;

  const InfoRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.trailingWidget,
    this.emphasizeTrailing = false,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: showDivider
            ? Border(
                bottom: BorderSide(
                  color: AppTokens.hairline(context),
                  width: 0.5,
                ),
              )
            : null,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: AppTokens.secondary(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Text(
                trailing!,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                  color: emphasizeTrailing
                      ? AppTokens.accentInk(context)
                      : AppTokens.primaryText(context),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          if (trailingWidget != null) trailingWidget!,
        ],
      ),
    );
  }
}

/// 设置行：图标 + 标题 + 可选副标题，行高 ≥54pt。
class SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool showDivider;
  final Widget? trailing;

  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.showDivider = true,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: showDivider
                ? Border(
                    bottom: BorderSide(
                      color: AppTokens.hairline(context),
                      width: 0.5,
                    ),
                  )
                : null,
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: AppTokens.secondary(context)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.1,
                        color: AppTokens.primaryText(context),
                      ),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            color: AppTokens.secondary(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: AppTokens.secondary(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选择行：左标签、右侧当前值与下拉箭头（点按弹出实色选项面板）。
class AppSelect extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool showDivider;

  const AppSelect({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          decoration: BoxDecoration(
            border: showDivider
                ? Border(
                    bottom: BorderSide(
                      color: AppTokens.hairline(context),
                      width: 0.5,
                    ),
                  )
                : null,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 5,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    color: AppTokens.primaryText(context),
                  ),
                ),
              ),
              Expanded(
                flex: 5,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppTokens.accentInk(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.expand_more,
                      size: 20,
                      color: AppTokens.secondary(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppSelectOption<T> {
  final T value;
  final String label;

  const AppSelectOption({required this.value, required this.label});
}

/// 底部选项面板：实色表面 + 52pt 选项行 + 选中勾选，替代 Material 下拉框。
Future<T?> showAppOptionSheet<T>(
  BuildContext context, {
  required String title,
  required List<AppSelectOption<T>> options,
  T? selected,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final bottom = MediaQuery.of(sheetContext).padding.bottom;
      final maxHeight = MediaQuery.of(sheetContext).size.height * 0.72;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: AppGlassSurface(
          blur: 28,
          opacity: 0.88,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: AppTokens.hairline(sheetContext),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.primaryText(sheetContext),
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (final option in options)
                        Pressable(
                          onTap: () =>
                              Navigator.of(sheetContext).pop(option.value),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 52),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: AppTokens.hairline(sheetContext),
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    option.label,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: AppTokens.primaryText(
                                        sheetContext,
                                      ),
                                    ),
                                  ),
                                ),
                                if (option.value == selected)
                                  Icon(
                                    Icons.check,
                                    size: 20,
                                    color: AppTokens.accent(sheetContext),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 统一弹窗外壳：实色表面、22pt 圆角、按钮区 44pt 以上。
class AppDialogShell extends StatelessWidget {
  final String title;
  final Widget content;
  final List<Widget> actions;

  const AppDialogShell({
    super.key,
    required this.title,
    required this.content,
    this.actions = const <Widget>[],
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: AppGlassSurface(
        blur: 28,
        opacity: 0.88,
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                color: AppTokens.primaryText(context),
              ),
            ),
            const SizedBox(height: 10),
            DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppTokens.secondary(context),
              ),
              child: content,
            ),
            if (actions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  for (var i = 0; i < actions.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: actions[i]),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 二次确认弹窗（取消 / 确认）。
Future<bool?> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String cancelText = '取消',
  String confirmText = '确定',
  bool destructive = false,
}) {
  return showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AppDialogShell(
      title: title,
      content: Text(message, textAlign: TextAlign.center),
      actions: <Widget>[
        AppSecondaryButton(
          text: cancelText,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        AppPrimaryButton(
          text: confirmText,
          destructive: destructive,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
                color: AppTokens.primaryText(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (unit != null)
            Text(
              unit!,
              style: TextStyle(
                fontSize: 11,
                color: AppTokens.secondary(context),
              ),
            ),
        ],
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  final String text;
  final IconData icon;

  const EmptyView({
    super.key,
    required this.text,
    this.icon = Icons.inbox_outlined,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 26, color: AppTokens.secondary(context)),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTokens.secondary(context)),
          ),
        ],
      ),
    );
  }
}
