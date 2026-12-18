import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ui.dart';

/// 顶部悬浮玻璃导航胶囊（Liquid Glass 功能层，与底部 Dock 共用同一套材质参数）。
/// 44pt 高、左右 16pt 边距、圆角 22，落在状态栏安全区下方 4pt；
/// 内容层不做玻璃，标题与按钮文字/图标均为实色。iOS 与非 iOS 渲染完全一致。
class GlassNavigationBar extends StatelessWidget {
  final bool isDark;
  final bool busy;
  final VoidCallback onThemeToggle;

  /// 顶部安全区高度，由顶层传入，避免 Scaffold 移除内边距后取不到状态栏高度。
  final double? topInset;

  const GlassNavigationBar({
    super.key,
    required this.isDark,
    required this.busy,
    required this.onThemeToggle,
    this.topInset,
  });

  @override
  Widget build(BuildContext context) {
    final inset = topInset ?? MediaQuery.of(context).viewPadding.top;
    final text = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
    final busyDark = isDark;
    final fill = isDark ? const Color(0xFF1C1C1E) : Colors.white;

    return SizedBox(
      height: inset + 56,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, inset + 4, 16, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              height: 44,
              padding: const EdgeInsets.only(left: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                // 顶部略亮的镜面高光 + 底部染色填充，玻璃才有“透镜”体积感。
                // BoxDecoration 不允许 color 与 gradient 同时存在，故把底色写进渐变。
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    fill.withOpacity(isDark ? 0.78 : 0.84),
                    fill.withOpacity(isDark ? 0.66 : 0.72),
                  ],
                ),
                border: Border.all(
                  color: AppTokens.glassBorder(context),
                  width: 0.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.26 : 0.07),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'T A O   W O R K',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                        color: text.withOpacity(0.55),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: isDark ? '切换到浅色模式' : '切换到深色模式',
                    child: Pressable(
                      onTap: onThemeToggle,
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: busy
                            ? Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: text,
                                  ),
                                ),
                              )
                            : Icon(
                                busyDark
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                                size: 21,
                                color: text,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
