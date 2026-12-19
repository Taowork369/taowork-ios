import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'player_page.dart';
import 'subscription.dart';
import 'tv_source.dart';

/// 直播页：从订阅的 M3U 拉取频道列表，按组展示，点选播放。
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  List<LiveChannel> _channels = <LiveChannel>[];
  List<String> _urls = <String>[];
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    Subscription.revision.addListener(_onSourcesChanged);
    _channels = Subscription.loadChannels();
    _urls = Subscription.loadLiveUrls();
    if (_channels.isEmpty && _urls.isNotEmpty) _refresh();
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onSourcesChanged);
    super.dispose();
  }

  /// 订阅导入后自动读取新的直播地址，并首次拉取频道。
  void _onSourcesChanged() {
    if (!mounted) return;
    setState(() {
      _urls = Subscription.loadLiveUrls();
      _channels = Subscription.loadChannels();
      _error = null;
    });
    if (_channels.isEmpty && _urls.isNotEmpty) _refresh();
  }

  Future<void> _refresh() async {
    if (_urls.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final List<LiveChannel> merged = <LiveChannel>[];
    final Set<String> seen = <String>{};
    String? lastError;
    for (final String url in _urls) {
      try {
        final String raw = await Maccms.fetchText(url);
        final List<LiveChannel> parsed =
            Subscription.parseM3uChannels(raw, fallbackName: '频道');
        for (final LiveChannel c in parsed) {
          if (seen.add(c.url)) merged.add(c);
        }
      } catch (e) {
        lastError = e.toString();
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (merged.isNotEmpty) {
        _channels = merged;
        Subscription.saveChannels(merged);
      } else if (lastError != null) {
        _error = '直播源加载失败：$lastError';
      }
    });
  }

  void _play(LiveChannel channel) {
    final TvSource source = TvSource(
      id: 'live_' + channel.url.hashCode.toString(),
      name: channel.name,
      url: channel.url,
      kind: 'network',
      group: channel.group,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PlayerPage(source: source),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: ListView(
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(
            16,
            AppTokens.topContentPadding(context),
            16,
            AppTokens.bottomContentPadding(context),
          ),
          children: <Widget>[
            PageHeading(
              title: '直播',
              subtitle: _channels.isEmpty ? '导入订阅后可使用' : '${_channels.length} 个频道',
            ),
            if (_urls.isNotEmpty)
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppSecondaryButton(
                      text: _loading ? '刷新中…' : '刷新频道',
                      icon: Icons.refresh,
                      onPressed: _loading ? null : _refresh,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _channels.isEmpty)
              _errorView()
            else if (_channels.isEmpty)
              _emptyState()
            else
              _channelList(),
          ],
        ),
      ),
    );
  }

  Widget _channelList() {
    final Map<String, List<LiveChannel>> groups = <String, List<LiveChannel>>{};
    for (final LiveChannel c in _channels) {
      groups.putIfAbsent(c.group, () => <LiveChannel>[]).add(c);
    }
    final List<Widget> children = <Widget>[];
    for (final MapEntry<String, List<LiveChannel>> e in groups.entries) {
      children.add(SectionTitle(title: e.key, trailing: '${e.value.length} 个'));
      children.add(const SizedBox(height: 6));
      for (final LiveChannel c in e.value) {
        children.add(_channelCard(c));
        children.add(const SizedBox(height: 8));
      }
      children.add(const SizedBox(height: 8));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _channelCard(LiveChannel c) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Pressable(
        onTap: () => _play(c),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppTokens.accentSoft(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.play_arrow_rounded, size: 22, color: AppTokens.accent(context)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                c.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: AppTokens.primaryText(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_outlined, size: 40, color: AppTokens.secondary(context)),
            const SizedBox(height: 10),
            Text(
              _error ?? '加载失败',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.live_tv_outlined, size: 46, color: AppTokens.secondary(context)),
            const SizedBox(height: 12),
            Text(
              '还没有直播频道',
              style: TextStyle(fontSize: 15, color: AppTokens.secondary(context)),
            ),
            const SizedBox(height: 6),
            Text(
              '在「订阅」页导入配置后，点「刷新频道」拉取。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
            ),
          ],
        ),
      ),
    );
  }
}
