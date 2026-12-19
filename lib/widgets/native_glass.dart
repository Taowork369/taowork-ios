import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glass_dock.dart';
import 'glass_nav_bar.dart';

/// Flutter 侧真正接入 iOS 原生 UIGlassEffect 的桥。
/// iOS 26/27 上导航栏与 Dock 使用平台视图渲染原生玻璃；其他平台回退到 Dart 近似实现。
const String _navViewType = 'com.taowork/glass_nav_bar';
const String _dockViewType = 'com.taowork/glass_dock';

class NativeGlassNavigationBar extends StatefulWidget {
  final bool isDark;
  final bool busy;
  final double? topInset;
  final VoidCallback onThemeToggle;

  const NativeGlassNavigationBar({
    super.key,
    required this.isDark,
    required this.busy,
    required this.onThemeToggle,
    this.topInset,
  });

  @override
  State<NativeGlassNavigationBar> createState() =>
      _NativeGlassNavigationBarState();
}

class _NativeGlassNavigationBarState extends State<NativeGlassNavigationBar> {
  static const MethodChannel _channel = MethodChannel(_navViewType);
  static const EventChannel _events = EventChannel('$_navViewType/events');

  StreamSubscription<dynamic>? _subscription;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    // 原生按钮点击事件走 EventChannel，避免依赖 Flutter 侧 MethodCallHandler 的注册时机。
    _subscription = _events.receiveBroadcastStream().listen((dynamic event) {
      if (!mounted) return;
      if (event == 'theme') widget.onThemeToggle();
    });
  }

  @override
  void didUpdateWidget(covariant NativeGlassNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    if (!_ready) return;
    try {
      await _channel.invokeMethod<void>('setTheme', widget.isDark);
      await _channel.invokeMethod<void>('setBusy', widget.busy);
    } on MissingPluginException {
      // 平台视图尚未注册时静默降级，Dart 兜底仍可交互。
    }
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return GlassNavigationBar(
        isDark: widget.isDark,
        busy: widget.busy,
        topInset: widget.topInset,
        onThemeToggle: widget.onThemeToggle,
      );
    }
    final inset = widget.topInset ?? MediaQuery.of(context).viewPadding.top;
    return SizedBox(
      height: inset + 56,
      child: UiKitView(
        viewType: _navViewType,
        creationParams: <String, dynamic>{
          'title': 'Tao-Work',
          'isDark': widget.isDark,
          'busy': widget.busy,
          'topInset': inset,
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (_) {
          _ready = true;
          unawaited(_sync());
        },
      ),
    );
  }
}

class NativeGlassDock extends StatefulWidget {
  final int selected;
  final List<String> titles;
  final List<IconData> icons;
  final bool isDark;
  final ValueChanged<int> onTap;

  const NativeGlassDock({
    super.key,
    required this.selected,
    required this.titles,
    required this.icons,
    required this.isDark,
    required this.onTap,
  });

  @override
  State<NativeGlassDock> createState() => _NativeGlassDockState();
}

class _NativeGlassDockState extends State<NativeGlassDock> {
  static const MethodChannel _channel = MethodChannel(_dockViewType);
  static const EventChannel _events = EventChannel('$_dockViewType/events');

  StreamSubscription<dynamic>? _subscription;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _subscription = _events.receiveBroadcastStream().listen((dynamic event) {
      if (!mounted) return;
      final index = event is int ? event : int.tryParse('$event');
      if (index != null && index >= 0 && index < widget.titles.length) {
        widget.onTap(index);
      }
    });
  }

  @override
  void didUpdateWidget(covariant NativeGlassDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    if (!_ready) return;
    try {
      await _channel.invokeMethod<void>('setSelected', widget.selected);
      await _channel.invokeMethod<void>('setTheme', widget.isDark);
    } on MissingPluginException {
      // 忽略：平台视图不可用时由 Flutter Dock 兜底。
    }
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return GlassDock(
        selected: widget.selected,
        titles: widget.titles,
        icons: widget.icons,
        onTap: widget.onTap,
      );
    }
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottom),
      height: 56,
      child: UiKitView(
        viewType: _dockViewType,
        creationParams: <String, dynamic>{
          'titles': widget.titles,
          'selected': widget.selected,
          'isDark': widget.isDark,
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (_) {
          _ready = true;
          unawaited(_sync());
        },
      ),
    );
  }
}
