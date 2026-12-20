import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'player_engine.dart';

/// 基于 video_player 的播放器实现。基于 MM 低遮挡影院 HUD 思路，
/// 但只用官方插件，不引入 media_kit / mpv。
class MediaPlayerController extends PlayerEngine {
  MediaPlayerController._();

  /// 每次播放创建新实例；旧实例由调用方 dispose，保证不同时持有多个。
  static Future<MediaPlayerController> create(String url) async {
    final MediaPlayerController c = MediaPlayerController._();
    await c.prepare(url);
    return c;
  }

  VideoPlayerController? _controller;
  Timer? _ticker;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _initialized = false;
  String? _error;

  @override
  bool get playing => _playing;
  @override
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  bool get initialized => _initialized;
  @override
  String? get error => _error;

  /// 首帧超时后给出可读降级提示（禁止黑屏无提示）。
  bool get firstFrameTimedOut => _firstFrameTimedOut;
  bool _firstFrameTimedOut = false;
  Timer? _firstFrameTimer;

  VideoPlayerController? get raw => _controller;

  @override
  Future<void> prepare(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      _error = '无效播放地址';
      notifyListeners();
      return;
    }
    final VideoPlayerController next = url.startsWith('file')
        ? VideoPlayerController.file(File(uri.toFilePath()))
        : VideoPlayerController.networkUrl(uri);
    _controller = next;
    try {
      await next.initialize();
      _initialized = true;
      _duration = next.value.duration;
      next.addListener(_onTick);
      // 首帧看门狗：8 秒内没有首帧则给出可读提示，不黑屏。
      _firstFrameTimer = Timer(const Duration(seconds: 8), () {
        if (!next.value.hasError && !next.value.isPlaying) {
          _firstFrameTimedOut = true;
          _error = '该源编码/字幕不支持，请切换线路或源';
          notifyListeners();
        }
      });
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        _position = next.value.position;
        _duration = next.value.duration;
        if (next.value.isPlaying) {
          _firstFrameTimer?.cancel();
          _firstFrameTimedOut = false;
        }
        notifyListeners();
      });
    } on Object catch (e) {
      _error = '播放初始化失败：$e';
      _initialized = false;
    }
    notifyListeners();
  }

  void _onTick() {
    final VideoPlayerController? c = _controller;
    if (c == null) return;
    if (c.value.hasError) {
      _error = '播放出错：${c.value.errorDescription ?? '未知错误'}';
    }
    _playing = c.value.isPlaying;
  }

  @override
  Future<void> play() async {
    final VideoPlayerController? c = _controller;
    if (c == null || !_initialized) return;
    await c.play();
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    final VideoPlayerController? c = _controller;
    if (c == null || !_initialized) return;
    await c.pause();
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration to) async {
    final VideoPlayerController? c = _controller;
    if (c == null || !_initialized) return;
    await c.seekTo(to);
    _position = to;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    _firstFrameTimer?.cancel();
    _firstFrameTimer = null;
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _controller = null;
    _initialized = false;
    super.dispose();
  }
}
