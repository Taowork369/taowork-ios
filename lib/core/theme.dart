import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'storage.dart';
import '../widgets/ui.dart';

enum AppThemeMode { light, dark }

class ThemeController extends ChangeNotifier {
  AppThemeMode _mode = AppThemeMode.light;

  AppThemeMode get mode => _mode;
  bool get isDark => _mode == AppThemeMode.dark;

  ThemeMode get materialThemeMode => isDark ? ThemeMode.dark : ThemeMode.light;

  Future<void> load() async {
    final value = Storage.getString(StorageKeys.themeMode);
    _mode = value == 'dark' ? AppThemeMode.dark : AppThemeMode.light;
    notifyListeners();
  }

  Future<void> setMode(AppThemeMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    await Storage.setString(
      StorageKeys.themeMode,
      mode == AppThemeMode.dark ? 'dark' : 'light',
    );
    notifyListeners();
  }

  /// 语义色板统一走 AppTokens：系统分组灰底 / 系统蓝强调 / iOS 语义前景色。
  ThemeData buildTheme() {
    final base = isDark ? ThemeData.dark() : ThemeData.light();
    final pageBg = isDark
        ? AppTokens.darkBackground
        : AppTokens.lightBackground;
    final fg = isDark ? AppTokens.darkText : AppTokens.lightText;
    final surface = isDark ? AppTokens.darkSurface : AppTokens.lightSurface;
    final accent = isDark ? AppTokens.darkBlue : AppTokens.blue;
    final hairline = isDark ? const Color(0x1AFFFFFF) : const Color(0x121D1D1F);
    final colorScheme = base.colorScheme.copyWith(
      primary: accent,
      onPrimary: isDark ? const Color(0xFF2A1A12) : Colors.white,
      secondary: accent,
      surface: surface,
      onSurface: fg,
    );
    return base.copyWith(
      // 固定中文字体族，避免系统字体回退到错误 cmap 时把「点播/订阅」等
      // 常用中文显示成乱码。iOS 必带苹方，缺失时由系统自动回退。
      fontFamily: 'PingFang SC',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: pageBg,
      // 玻璃兜底：任何 Material/BottomSheet 的默认实色都不得垫在原生玻璃层下方，
      // 否则 UIGlassEffect 模糊到实色就会显得不透明、像多铺了一层背景。
      canvasColor: Colors.transparent,
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        elevation: 0,
      ),
      useMaterial3: false,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withOpacity(0.22),
        selectionHandleColor: accent,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: pageBg,
        foregroundColor: fg,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: fg,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(
        color: hairline,
        thickness: 0.5,
        space: 0.5,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? const Color(0xFF1C1C1E)
            : const Color(0xFF1D1D1F),
        contentTextStyle: const TextStyle(
          fontSize: 15,
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 6,
      ),
    );
  }
}
