import 'package:flutter/foundation.dart';

/// 播放器抽象接口。本次仅 MediaPlayerController 一个实现（video_player）。
/// 后续可替换为 AVPlayer / mpv 而不动播放页 UI。
abstract class PlayerEngine extends ChangeNotifier {
  Future<void> prepare(String url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  bool get playing;
  Duration get position;
  Duration get duration;
  bool get initialized;
  String? get error;
}
