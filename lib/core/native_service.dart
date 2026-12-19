import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// 封装 iOS 原生能力：Vision OCR、图片保存、剪贴板图片、企微跳转、玻璃 Dock。
class NativeService {
  static const MethodChannel _channel = MethodChannel('com.taowork/native');
  static const MethodChannel _dockChannel = MethodChannel('com.taowork/glass_dock');
  static const EventChannel _dockEvents = EventChannel('com.taowork/glass_dock/events');
  static const MethodChannel _navChannel = MethodChannel('com.taowork/glass_nav_bar');
  static const EventChannel _navEvents =
      EventChannel('com.taowork/glass_nav_bar/events');

  /// Vision 文字识别，返回按位置排列的识别项。
  static Future<List<Map<String, dynamic>>> recognizeText(
    String path, {
    List<String> languages = const ['zh-Hans', 'en-US'],
  }) async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('recognizeText', <String, Object>{
        'path': path,
        'languages': languages,
      });
      if (result == null) return const <Map<String, dynamic>>[];
      return result
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } on PlatformException {
      return const <Map<String, dynamic>>[];
    }
  }

  /// 保存图片到系统相册。
  static Future<bool> saveImageToPhotos(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>('saveImageToPhotos', <String, Object>{
        'path': path,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// 拉起企业微信；已安装跳 App，否则返回 false。
  static Future<bool> openWeCom() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openWeCom');
      return ok ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> isWeComInstalled() async {
    try {
      final ok = await _channel.invokeMethod<bool>('isWeComInstalled');
      return ok ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// 用 iOS 原生 NSString 解码中文网页/采集接口字节（GBK/GB18030/Big5 等）。
  /// Dart 的 dart:convert 不带 GBK 表，强行按 UTF-8 解会出现乱码。
  static Future<String?> decodeText(
    Uint8List bytes, {
    String? charset,
  }) async {
    try {
      return await _channel.invokeMethod<String>('decodeText', <String, Object?>{
        'bytes': bytes,
        'charset': charset,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 调起 iOS 文件选择器，读取用户选择的配置 / M3U 文本。
  /// 返回 {name, text}；用户取消返回 null。
  static Future<Map<String, dynamic>?> pickTextFile() async {
    try {
      final Map<dynamic, dynamic>? result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('pickTextFile');
      if (result == null) return null;
      return Map<String, dynamic>.from(result);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 原生 Dock 点击流。
  static Stream<int> get dockTaps => _dockEvents
      .receiveBroadcastStream()
      .where((e) => e is int)
      .map((e) => e as int);

  /// 通知原生 Dock 当前选中项。
  static Future<void> setDockSelected(int index) async {
    try {
      await _dockChannel.invokeMethod<void>('setSelected', index);
    } on PlatformException {
      // 忽略：非 iOS 或旧版本
    }
  }

  /// 原生玻璃导航栏按钮事件（theme / capture ...）。
  static Stream<String> get navActions =>
      _navEvents.receiveBroadcastStream().where((e) => e is String).map((e) => e as String);

  static Future<void> setNavTitle(String title) async {
    try {
      await _navChannel.invokeMethod<void>('setTitle', title);
    } on PlatformException {
      // 忽略：非 iOS 或旧版本
    }
  }

  /// 滚动进度 0~1，驱动大标题折叠与玻璃 tint 渐变。
  static Future<void> setNavScrollProgress(double progress) async {
    try {
      await _navChannel.invokeMethod<void>('setScrollProgress', progress);
    } on PlatformException {
      // 忽略：非 iOS 或旧版本
    }
  }

  static Future<void> setNavTheme(bool isDark) async {
    try {
      await _navChannel.invokeMethod<void>('setTheme', isDark);
    } on PlatformException {
      // 忽略：非 iOS 或旧版本
    }
  }

  /// toolbar 忙碌指示（对应 GestaltX 的 topBarTrailing ProgressView）。
  static Future<void> setNavBusy(bool busy) async {
    try {
      await _navChannel.invokeMethod<void>('setBusy', busy);
    } on PlatformException {
      // 忽略：非 iOS 或旧版本
    }
  }
}
