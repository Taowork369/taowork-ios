import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../widgets/ui.dart';
import 'tv_source.dart';

/// 影院播放器：全屏、可隐藏 HUD、拖拽进度、倍速、双击暂停、左右滑快进快退。
/// 借用 Marco Movie 的「低遮挡通透影院 HUD」思路，但用官方 video_player 实现，
/// 无原生代码、无额外依赖。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.source});

  final TvSource source;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  String? _error;
  bool _hudVisible = true;
  bool _locked = false;
  Timer? _hudTimer;
  double _speed = 1.0;
  int _lastSavedMs = 0;
  int _resumeMs = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _setup();
  }

  Future<void> _setup() async {
    final TvSource source = widget.source;
    VideoPlayerController controller;
    try {
      if (source.isNetwork) {
        controller = VideoPlayerController.networkUrl(Uri.parse(source.url));
      } else {
        controller = VideoPlayerController.file(File(source.url));
      }
      _controller = controller;
      await controller.initialize();
      if (!mounted) return;
      // 续播：从本地记录的位置恢复，但不能超过总时长。
      final int resumeMs = source.positionMs;
      _resumeMs = resumeMs;
      final int totalMs = controller.value.duration.inMilliseconds;
      if (resumeMs > 0 && resumeMs < totalMs - 1000) {
        await controller.seekTo(Duration(milliseconds: resumeMs));
      }
      setState(() => _initialized = true);
      await controller.play();
      _scheduleHideHud();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '视频加载失败：${e.toString()}');
    }
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _controller?.dispose();
    super.dispose();
  }

  void _persistPosition() {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
      final int ms = c.value.position.inMilliseconds;
      // 每 3 秒才写一次，避免频繁 IO。
      if ((ms - _lastSavedMs).abs() < 3000) return;
      _lastSavedMs = ms;
      _resumeMs = ms;
      // 退出时通过 Navigator.pop 把最新位置返回，由调用方统一持久化。
    }

    TvSource _resultSource() => widget.source.copyWithPosition(_resumeMs);

    void _finish() {
      _persistPosition();
      Navigator.of(context).pop(_resultSource());
    }

  void _scheduleHideHud() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      final bool playing = _controller?.value.isPlaying ?? false;
      if (playing && !_locked && mounted) {
        setState(() => _hudVisible = false);
      }
    });
  }

  void _pokeHud() {
    if (!mounted) return;
    setState(() => _hudVisible = true);
    _scheduleHideHud();
  }

  void _togglePlay() {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      c.pause();
      _persistPosition();
    } else {
      c.play();
    }
    _pokeHud();
  }

  void _seekBy(Duration delta) {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final Duration target = c.value.position + delta;
    final Duration duration = c.value.duration;
    final Duration clamped = target < Duration.zero
        ? Duration.zero
        : (target > duration ? duration : target);
    c.seekTo(clamped);
    _pokeHud();
  }

  void _cycleSpeed() {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    const List<double> speeds = <double>[1.0, 1.25, 1.5, 2.0, 0.75];
    final int idx = speeds.indexOf(_speed);
    _speed = speeds[(idx + 1) % speeds.length];
    c.setPlaybackSpeed(_speed);
    _pokeHud();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _finish();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.error_outline, size: 44, color: AppTokens.dangerInk(context)),
              const SizedBox(height: 14),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: AppTokens.primaryText(context)),
              ),
              const SizedBox(height: 18),
              AppSecondaryButton(
                text: '返回',
                onPressed: _finish,
              ),
            ],
          ),
        ),
      );
    }
    if (!_initialized || _controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _locked ? _pokeHud : _toggleHud,
      onDoubleTap: _locked ? null : _togglePlay,
      onLongPress: _locked ? null : () => _seekBy(const Duration(seconds: 10)),
      onHorizontalDragUpdate: _locked
          ? null
          : (DragUpdateDetails d) {
              if (d.primaryDelta != null) {
                _seekBy(Duration(milliseconds: (d.primaryDelta! * 40).round()));
              }
            },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Center(
            child: AspectRatio(
              aspectRatio: _controller!.value.aspectRatio == 0
                  ? 16 / 9
                  : _controller!.value.aspectRatio,
              child: VideoPlayer(_controller!),
            ),
          ),
          if (_hudVisible && !_locked) _topBar(context),
          if (_hudVisible && !_locked) _bottomBar(context),
          if (_locked) _lockBadge(context),
          if (_controller!.value.isBuffering)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }

  void _toggleHud() {
    if (_hudVisible) {
      setState(() => _hudVisible = false);
      _hudTimer?.cancel();
    } else {
      _pokeHud();
    }
  }

  Widget _topBar(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.of(context).viewPadding.top + 8,
          12,
          30,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xCC000000), Color(0x00000000)],
          ),
        ),
        child: Row(
          children: <Widget>[
            _circleButton(Icons.arrow_back_ios_new, () {
              _persistPosition();
              _finish();
            }),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    widget.source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.source.group,
                    style: const TextStyle(fontSize: 12, color: Color(0xB3FFFFFF)),
                  ),
                ],
              ),
            ),
            _circleButton(
              _locked ? Icons.lock : Icons.lock_open,
              () {
                setState(() => _locked = !_locked);
                if (!_locked) _pokeHud();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final VideoPlayerValue value = _controller!.value;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          28,
          16,
          MediaQuery.of(context).viewPadding.bottom + 14,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0x00000000), Color(0xDD000000)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _progressBar(context, value),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                _speedButton(context),
                const SizedBox(width: 14),
                _circleButton(
                  value.isPlaying ? Icons.pause : Icons.play_arrow,
                  _togglePlay,
                ),
                const SizedBox(width: 8),
                _circleButton(Icons.replay_10, () => _seekBy(const Duration(seconds: -10))),
                const SizedBox(width: 8),
                _circleButton(Icons.forward_10, () => _seekBy(const Duration(seconds: 10))),
                const Spacer(),
                Text(
                  '${_fmt(value.position)} / ${_fmt(value.duration)}',
                  style: const TextStyle(fontSize: 13, color: Color(0xE6FFFFFF)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _progressBar(BuildContext context, VideoPlayerValue value) {
    final double max = value.duration.inMilliseconds.toDouble().clamp(1.0, 1e12);
    final double pos = value.position.inMilliseconds.toDouble().clamp(0.0, max);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: AppTokens.blue,
        inactiveTrackColor: const Color(0x66FFFFFF),
        thumbColor: Colors.white,
      ),
      child: Slider(
        min: 0,
        max: max,
        value: pos,
        onChanged: (double v) {
          _controller?.seekTo(Duration(milliseconds: v.round()));
          _pokeHud();
        },
      ),
    );
  }

  Widget _speedButton(BuildContext context) {
    return GestureDetector(
      onTap: _cycleSpeed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.16),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '${_speed.toStringAsFixed(_speed == 1.0 ? 0 : 2)}x',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _circleButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    );
  }

  Widget _lockBadge(BuildContext context) {
    return Positioned(
      top: MediaQuery.of(context).viewPadding.top + 16,
      right: 16,
      child: GestureDetector(
        onTap: () {
          setState(() => _locked = false);
          _pokeHud();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.lock, size: 15, color: Colors.white),
              SizedBox(width: 6),
              Text('已锁定 · 点按解锁', style: TextStyle(fontSize: 12, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final int total = d.inSeconds;
    final int h = total ~/ 3600;
    final int m = (total % 3600) ~/ 60;
    final int s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0
        ? '${two(h)}:${two(m)}:${two(s)}'
        : '${two(m)}:${two(s)}';
  }
}
