import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/http_client.dart';
import '../core/player/media_player_controller.dart';
import '../theme/media_tokens.dart';

/// 播放页外壳：进入先显海报占位 + 缓冲指示，低遮挡影院 HUD。
/// 单一 controller 实例，dispose 时释放。
class MediaPlayerPage extends StatefulWidget {
  const MediaPlayerPage({
    super.key,
    required this.url,
    required this.title,
    this.episodes = const <String, String>{},
    this.sourceId = '',
  });

  final String url;
  final String title;

  /// 选集数据（集名 → 播放地址），由详情页作为路由参数传入，避免重复拉取。
  final Map<String, String> episodes;
  final String sourceId;

  @override
  State<MediaPlayerPage> createState() => _MediaPlayerPageState();
}

class _MediaPlayerPageState extends State<MediaPlayerPage> {
  MediaPlayerController? _controller;
  bool _showHud = true;
  bool _probing = true;
  String? _probeError;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    // 起播前轻量可达探测：2s 短超时，失败直接给出可读提示，不黑屏。
    final bool reachable = await MediaHttpClient.instance.probe(widget.url);
    if (!mounted) return;
    if (!reachable) {
      setState(() {
        _probing = false;
        _probeError = '该源编码/字幕不支持，请切换线路或源';
      });
      return;
    }
    setState(() => _probing = false);
    final MediaPlayerController c = await MediaPlayerController.create(widget.url);
    if (!mounted) {
      c.dispose();
      return;
    }
    c.addListener(_onChanged);
    setState(() => _controller = c);
    await c.play();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final MediaPlayerController? c = _controller;
    if (c != null) {
      c.removeListener(_onChanged);
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final MediaPlayerController? c = _controller;
    final bool ready = c != null && c.initialized;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showHud = !_showHud),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (ready && c.raw != null && _probeError == null)
              Center(
                child: AspectRatio(
                  aspectRatio: c.raw!.value.aspectRatio == 0
                      ? 16 / 9
                      : c.raw!.value.aspectRatio,
                  child: VideoPlayer(c.raw!),
                ),
              )
            else if (_probeError == null)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: MediaTokens.s4),
                    Text(
                      _probing ? '正在检测片源…' : '正在缓冲…',
                      style: const TextStyle(
                        fontSize: MediaTokens.captionSize,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            if (_probeError != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(MediaTokens.s8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.error_outline, color: Colors.white70, size: 44),
                      const SizedBox(height: MediaTokens.s4),
                      Text(
                        _probeError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: MediaTokens.captionSize,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (c?.error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(MediaTokens.s8),
                  child: Text(
                    c!.error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: MediaTokens.captionSize,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (ready && c!.initialized)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedOpacity(
                  opacity: _showHud ? 1 : 0,
                  duration: MediaTokens.transition,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MediaTokens.s5,
                      vertical: MediaTokens.s4,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: MediaTokens.playerHudGradient,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: MediaTokens.bodySize,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: MediaTokens.s2),
                        Row(
                          children: <Widget>[
                            Semantics(
                              button: true,
                              label: c.playing ? '暂停' : '播放',
                              child: GestureDetector(
                                onTap: () => c.playing ? c.pause() : c.play(),
                                child: const Padding(
                                  padding: EdgeInsets.all(MediaTokens.s2),
                                  child: Icon(
                                    Icons.play_arrow,
                                    size: 28,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              _fmt(c.position),
                              style: const TextStyle(
                                fontSize: MediaTokens.microSize,
                                color: Colors.white70,
                              ),
                            ),
                            Expanded(
                              child: VideoPlayerProgress(controller: c),
                            ),
                            Text(
                              _fmt(c.duration),
                              style: const TextStyle(
                                fontSize: MediaTokens.microSize,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: Semantics(
                  button: true,
                  label: '返回',
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.all(MediaTokens.s4),
                      child: Icon(Icons.arrow_back, color: Colors.white, size: 28),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VideoPlayerProgress extends StatelessWidget {
  const VideoPlayerProgress({super.key, required this.controller});

  final MediaPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final double max = controller.duration.inMilliseconds.toDouble();
    final double value = max <= 0
        ? 0
        : controller.position.inMilliseconds.toDouble().clamp(0.0, max);
    return Slider(
      value: value,
      max: max <= 0 ? 1 : max,
      onChanged: (double v) => controller.seek(Duration(milliseconds: v.toInt())),
      activeColor: Colors.white,
      inactiveColor: Colors.white54,
    );
  }
}
