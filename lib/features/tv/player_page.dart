import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/native_service.dart';
import '../../widgets/ui.dart';
import 'playback_support.dart';
import 'tv_remote.dart';
import 'tv_source.dart';

/// 影院播放器：全屏、可隐藏 HUD、拖拽进度、倍速、双击暂停、左右滑快进快退。
/// 支持多线路自动切换：首帧超时或线路失败时自动尝试下一条，减少缓冲等待。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.source,
    this.alternates = const <TvSource>[],
  });

  final TvSource source;
  final List<TvSource> alternates;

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
  Timer? _stallTimer;
  Timer? _tickTimer;
  double _speed = 1.0;
  int _lastSavedMs = 0;
  int _resumeMs = 0;
  bool _firstFrameReady = false;
  bool _lastBuffering = false;
  bool _switching = false;
  int _candidateIndex = 0;
  late final List<TvSource> _candidates;

  // 默认直接调用 iOS 系统播放器；内置播放器作为可用性兜底。
  StreamSubscription<Map<String, dynamic>>? _playerEvents;
  bool _systemOpened = false;
  bool _useEmbedded = false;
  bool _landscape = false;

  TvSource get _currentSource => _candidates[_candidateIndex];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _candidates = <TvSource>[widget.source, ...widget.alternates]
        .where((TvSource s) => PlaybackSupport.supports(s.url))
        .toList();
    if (_candidates.isEmpty) _candidates.add(widget.source);
    _resumeMs = widget.source.positionMs;
    _playerEvents =
        NativeService.systemPlayerEvents.listen(_onSystemPlayerClosed);
    TvRemote.uiRequest.addListener(_onRemoteUi);
    unawaited(_openSystemPlayer());
  }

  void _onRemoteUi() {
    final Map<String, dynamic>? req = TvRemote.uiRequest.value;
    if (req == null || !mounted) return;
    final String action = req['action']?.toString() ?? '';
    if (action == 'orientation') {
      final bool landscape = req['landscape'] == true;
      _landscape = landscape;
      unawaited(NativeService.setLandscape(landscape));
      setState(() {});
      return;
    }
    if (action == 'systemPlayer' && _useEmbedded) {
      unawaited(_openSystemPlayer());
      return;
    }
    if (_useEmbedded) {
      if (action == 'speed' && req['speed'] is num) {
        _speed = (req['speed'] as num).toDouble();
        _controller?.setPlaybackSpeed(_speed);
        _pokeHud();
      } else if (action == 'seek' && req['seconds'] is num) {
        _seekBy(Duration(milliseconds: ((req['seconds'] as num).toDouble() * 1000).round()));
      } else if (action == 'playback') {
        final String command = (req['command'] ?? 'toggle').toString();
        final VideoPlayerController? c = _controller;
        if (c != null && c.value.isInitialized) {
          if (command == 'pause') {
            c.pause();
            _persistPosition();
          } else if (command == 'play') {
            c.play();
          } else {
            _togglePlay();
          }
          _pokeHud();
        }
      } else if (action == 'lock') {
        setState(() => _locked = req['locked'] == true);
        _pokeHud();
      } else if (action == 'nextLine' && _candidates.length > 1) {
        unawaited(_openCandidate((_candidateIndex + 1) % _candidates.length));
      }
    }
  }

  Future<void> _openSystemPlayer() async {
    final bool ok = await NativeService.openSystemPlayer(
      _currentSource.url,
      positionMs: _resumeMs,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        _systemOpened = true;
        _useEmbedded = false;
      });
      return;
    }
    // 非 iOS / 系统播放器不可用时无感降级，不让用户卡住。
    setState(() => _useEmbedded = true);
    _snack('系统播放器不可用，已切换内置播放器');
    await _setup();
  }

  void _onSystemPlayerClosed(Map<String, dynamic> event) {
    if (!mounted || !_systemOpened) return;
    final Object? ms = event['positionMs'];
    if (ms is int) _resumeMs = ms;
    _systemOpened = false;
    _finish();
  }

  Future<void> _switchToEmbedded() async {
    await NativeService.closeSystemPlayer();
    if (!mounted) return;
    setState(() {
      _systemOpened = false;
      _useEmbedded = true;
    });
    await _setup();
  }

  Future<void> _toggleLandscape() async {
    _landscape = !_landscape;
    await NativeService.setLandscape(_landscape);
    if (mounted) setState(() {});
  }

  Future<void> _setup() async {
    await _openCandidate(0);
  }

  Future<void> _openCandidate(int index) async {
    if (index >= _candidates.length) {
      if (!mounted) return;
      setState(() {
        _switching = false;
        _error = '所有线路均无法播放，请返回换一个片源';
      });
      return;
    }
    _stallTimer?.cancel();
    _tickTimer?.cancel();
    _controller?.removeListener(_onControllerUpdate);
    _controller?.dispose();

    setState(() {
      _switching = true;
      _candidateIndex = index;
      _initialized = false;
      _error = null;
      _firstFrameReady = false;
      _lastBuffering = false;
    });

    final TvSource source = _candidates[index];
    VideoPlayerController controller;
    try {
      controller = source.isNetwork
          ? VideoPlayerController.networkUrl(Uri.parse(source.url))
          : VideoPlayerController.file(File(source.url));
      _controller = controller;
      controller.addListener(_onControllerUpdate);
      await controller.initialize();
      if (!mounted) return;
      if (index == 0 && _resumeMs > 0) {
        final int totalMs = controller.value.duration.inMilliseconds;
        if (_resumeMs < totalMs - 1000) {
          await controller.seekTo(Duration(milliseconds: _resumeMs));
        }
      }
      await controller.setPlaybackSpeed(_speed);
      await controller.play();
      if (!mounted) return;
      setState(() {
        _initialized = true;
        _switching = false;
      });
      _startStallWatch();
      _startTick();
      _scheduleHideHud();
    } catch (e) {
      if (!mounted) return;
      if (index + 1 < _candidates.length) {
        await _openCandidate(index + 1);
      } else {
        setState(() {
          _switching = false;
          _error = '视频加载失败：${_short(e)}';
        });
      }
    }
  }

  String _short(Object e) {
    final String text = e.toString().replaceAll(RegExp(r'\s+'), ' ');
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }

  void _startStallWatch() {
    _stallTimer?.cancel();
    _stallTimer = Timer(const Duration(seconds: 7), () {
      if (!mounted || _firstFrameReady || _switching) return;
      final VideoPlayerController? c = _controller;
      if (c == null || !c.value.isInitialized) return;
      if (c.value.isPlaying || c.value.position.inMilliseconds > 0) {
        _firstFrameReady = true;
        return;
      }
      if (_candidateIndex + 1 < _candidates.length) {
        _snack('线路较慢，正在自动切换…');
        unawaited(_openCandidate(_candidateIndex + 1));
      }
    });
  }

  void _startTick() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || !_hudVisible) return;
      setState(() {});
    });
  }

  void _onControllerUpdate() {
    final VideoPlayerController? c = _controller;
    if (c == null || !mounted) return;
    final VideoPlayerValue v = c.value;
    if (v.hasError && !_switching) {
      unawaited(_openCandidate(_candidateIndex + 1));
      return;
    }
    if (!_firstFrameReady &&
        (v.isPlaying || v.position.inMilliseconds > 0)) {
      _firstFrameReady = true;
      _stallTimer?.cancel();
    }
    if (v.isBuffering != _lastBuffering) {
      _lastBuffering = v.isBuffering;
      setState(() {});
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _stallTimer?.cancel();
    _tickTimer?.cancel();
    TvRemote.uiRequest.removeListener(_onRemoteUi);
    unawaited(_playerEvents?.cancel() ?? Future<void>.value());
    if (_systemOpened) unawaited(NativeService.closeSystemPlayer());
    if (_landscape) unawaited(NativeService.setLandscape(false));
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _controller?.removeListener(_onControllerUpdate);
    _controller?.dispose();
    super.dispose();
  }

  void _persistPosition() {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final int ms = c.value.position.inMilliseconds;
    if ((ms - _lastSavedMs).abs() < 3000) return;
    _lastSavedMs = ms;
    _resumeMs = ms;
  }

  TvSource _resultSource() => TvSource(
        id: _currentSource.id,
        name: _currentSource.name,
        url: _currentSource.url,
        kind: _currentSource.kind,
        group: _currentSource.group,
        positionMs: _resumeMs,
      );

  void _finish() {
    if (_useEmbedded) _persistPosition();
    if (_landscape) unawaited(NativeService.setLandscape(false));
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
    if (_systemOpened) return _systemScreen(context);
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
              if (_candidateIndex + 1 < _candidates.length)
                AppSecondaryButton(
                  text: '切换下一条线路',
                  onPressed: () => unawaited(_openCandidate(_candidateIndex + 1)),
                )
              else
                AppSecondaryButton(text: '返回', onPressed: _finish),
            ],
          ),
        ),
      );
    }
    if (!_initialized || _controller == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              _switching
                  ? '正在连接线路 ${_candidateIndex + 1}/${_candidates.length}…'
                  : '正在准备播放器…',
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
            if (_candidateIndex + 1 < _candidates.length)
              TextButton(
                onPressed: () => unawaited(_openCandidate(_candidateIndex + 1)),
                child: const Text(
                  '太慢？切换线路',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
          ],
        ),
      );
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
            const IgnorePointer(
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  /// 系统播放器已全屏展示时的过渡页：只保留必要的操作与返回路径。
  Widget _systemScreen(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: Colors.white70),
            const SizedBox(height: 18),
            Text(
              '正在使用系统播放器',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _currentSource.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  height: 44,
                  child: TextButton(
                    onPressed: () => unawaited(_toggleLandscape()),
                    child: Text(
                      _landscape ? '切回竖屏' : '横屏播放',
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  height: 44,
                  child: TextButton(
                    onPressed: () => unawaited(_switchToEmbedded()),
                    child: const Text(
                      '用内置播放器',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () {
                  unawaited(NativeService.closeSystemPlayer());
                  _finish();
                },
                child: const Text(
                  '返回详情页',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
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
            _circleButton(Icons.arrow_back_ios_new, _finish, '返回'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _currentSource.name,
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
                    '${_currentSource.group} · 线路 ${_candidateIndex + 1}/${_candidates.length}',
                    style: const TextStyle(fontSize: 12, color: Color(0xB3FFFFFF)),
                  ),
                ],
              ),
            ),
            if (_candidates.length > 1)
              TextButton(
                onPressed: () => unawaited(
                  _openCandidate(
                    (_candidateIndex + 1) % _candidates.length,
                  ),
                ),
                child: const Text(
                  '换线',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            _circleButton(
              _landscape ? Icons.stay_current_portrait : Icons.screen_rotation,
              () => unawaited(_toggleLandscape()),
              _landscape ? '切回竖屏' : '横屏播放',
            ),
            const SizedBox(width: 8),
            _circleButton(
              Icons.open_in_new,
              () => unawaited(_openSystemPlayer()),
              '使用系统播放器',
            ),
            const SizedBox(width: 8),
            _circleButton(
              _locked ? Icons.lock : Icons.lock_open,
              () {
                setState(() => _locked = !_locked);
                if (!_locked) _pokeHud();
              },
              _locked ? '解除锁定' : '锁定播放控制',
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
                  value.isPlaying ? '暂停' : '播放',
                ),
                const SizedBox(width: 8),
                _circleButton(
                  Icons.replay_10,
                  () => _seekBy(const Duration(seconds: -10)),
                  '后退 10 秒',
                ),
                const SizedBox(width: 8),
                _circleButton(
                  Icons.forward_10,
                  () => _seekBy(const Duration(seconds: 10)),
                  '前进 10 秒',
                ),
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
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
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

  Widget _circleButton(IconData icon, VoidCallback onTap, String label) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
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
          constraints: const BoxConstraints(minHeight: 44),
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
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }
}
