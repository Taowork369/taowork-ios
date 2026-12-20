/// 媒体模块设计令牌。依据 apple-design HIG：
/// typography.md › Ensuring legibility（最小 11pt）、accessibility.md › Vision（4.5:1）、
/// accessibility.md › Mobility（44×44pt）、tokens.md › Spacing/Radii（skill suggestion）、
/// materials.md › Liquid Glass（玻璃仅用于功能层）、dark-mode.md › Dark Mode colors（语义色）。
/// 页面禁止硬编码尺寸与颜色。
library;

import 'package:flutter/material.dart';

class MediaTokens {
  MediaTokens._();

  // 间距刻度（tokens.md › Spacing，skill suggestion）
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;

  // 圆角（tokens.md › Radii，skill suggestion）
  static const double radiusSmall = 10;
  static const double radiusControl = 12;
  static const double radiusCard = 14;
  static const double radiusSheet = 22;

  // 容器边距
  static const double pageMargin = s4;

  // 点击热区（accessibility.md › Mobility，Apple text）
  static const double minHit = 44;

  // 海报比例 2:3（统一由 PosterCard 定义）
  static const double posterAspect = 2 / 3;

  // 字号（typography.md › Specifications，Apple text）
  static const double titleSize = 22;
  static const double sectionSize = 20;
  static const double bodySize = 17;
  static const double captionSize = 13;
  static const double microSize = 11;

  // 转场（tokens.md › Motion，skill suggestion）
  static const Duration transition = Duration(milliseconds: 320);

  // 语义色（dark-mode.md › Dark Mode colors：明暗双值，禁止硬编码到页面）
  static Color pageBg(BuildContext context) =>
      Theme.of(context).scaffoldBackgroundColor;
  static Color surface(BuildContext context) => Theme.of(context).cardColor;
  static Color text(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;
  static Color secondaryText(BuildContext context) =>
      text(context).withValues(alpha: 0.62);
  static Color accent(BuildContext context) =>
      Theme.of(context).colorScheme.primary;
  static Color scrim(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xB3000000)
          : const Color(0x99000000);

  /// 全出血 Hero 顶部→底部渐隐遮罩（MM 风格）。
  static const List<Color> heroGradient = <Color>[
    Color(0x66000000),
    Color(0x00000000),
    Color(0xEE000000),
  ];
  static const List<double> heroGradientStops = <double>[0, 0.4, 1];

  /// 详情头图遮罩（比 Hero 略浅）。
  static const List<Color> detailGradient = <Color>[
    Color(0x4D000000),
    Color(0x00000000),
    Color(0xEE000000),
  ];
  static const List<double> detailGradientStops = <double>[0, 0.35, 1];

  /// 播放 HUD 底部遮罩。
  static const List<Color> playerHudGradient = <Color>[
    Color(0x00000000),
    Color(0xCC000000),
  ];

  /// 海报底部标题遮罩。
  static const List<Color> posterGradient = <Color>[
    Color(0x00000000),
    Color(0x00000000),
    Color(0x99000000),
  ];
  static const List<double> posterGradientStops = <double>[0.55, 0.7, 1];

  /// 海报阴影（轻量，仅内容卡片边缘，不用于玻璃功能层）。
  static List<BoxShadow> cardShadow(BuildContext context) => <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark ? 0.42 : 0.16,
          ),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
      ];
}
