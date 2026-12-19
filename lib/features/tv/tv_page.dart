import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../widgets/ui.dart';
import 'live_page.dart';
import 'player_page.dart';
import 'subscription_page.dart';
import 'tv_source.dart';
import 'vod_page.dart';

/// TV 影视中心总入口：点播 / 直播 / 片源 / 订阅 四个板块。
/// 应用不内置任何资源，点播与直播的站点全部来自用户自行导入的订阅。
class TvPage extends StatefulWidget {
  const TvPage({super.key});

  @override
  State<TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<TvPage> {
  String _section = 'vod';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                AppTokens.topContentPadding(context),
                16,
                10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const PageHeading(title: 'TV', subtitle: '点播 · 直播 · 片源'),
                  const SizedBox(height: 10),
                  AppSegmented<String>(
                    values: const <String>['vod', 'live', 'source', 'sub'],
                    labels: const <String>['点播', '直播', '片源', '订阅'],
                    groupValue: _section,
                    onChanged: (String v) => setState(() => _section = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: const <String>['vod', 'live', 'source', 'sub'].indexOf(_section),
                children: <Widget>[
                  const VodPage(),
                  const LivePage(),
                  const _SourcePage(),
                  SubscriptionPage(
                    onImported: (bool hasVodSources) => setState(() {
                      _section = hasVodSources ? 'vod' : 'live';
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 原有片源管理：视频直链 / M3U 列表 / 本地视频。
class _SourcePage extends StatefulWidget {
  const _SourcePage();

  @override
  State<_SourcePage> createState() => _SourcePageState();
}

class _SourcePageState extends State<_SourcePage> {
  List<TvSource> _sources = <TvSource>[];

  @override
  void initState() {
    super.initState();
    _sources = TvRepository.load();
  }

  Future<void> _persist() async {
    await TvRepository.save(_sources);
  }

  Future<void> _play(TvSource source) async {
    final TvSource? updated = await Navigator.of(context).push<TvSource>(
      MaterialPageRoute<TvSource>(
        builder: (BuildContext context) => PlayerPage(source: source),
      ),
    );
    if (updated == null || !mounted) return;
    final int index = _sources.indexWhere((TvSource s) => s.id == updated.id);
    if (index >= 0) {
      setState(() => _sources[index] = updated);
      await _persist();
    }
  }

  void _remove(TvSource source) {
    setState(() => _sources.removeWhere((TvSource s) => s.id == source.id));
    _persist();
    _snack('已删除片源');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _addLink() async {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController urlCtrl = TextEditingController();
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AppDialogShell(
        title: '添加视频直链',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: '名称（可留空）',
                hintText: '例如：演示影片',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: '视频地址',
                hintText: 'https://.../video.m3u8 或 .mp4',
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 10),
            const Text(
              '仅播放你有权限访问的视频；App 不内置任何片源。',
              style: TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
            ),
          ],
        ),
        actions: <Widget>[
          AppSecondaryButton(
            text: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
          AppPrimaryButton(
            text: '添加',
            onPressed: () {
              final String url = urlCtrl.text.trim();
              if (url.isEmpty ||
                  (!url.startsWith('http') && !url.startsWith('file'))) {
                _snack('请输入 http(s) 或 file 开头的地址');
                return;
              }
              Navigator.of(context).pop('ok');
            },
          ),
        ],
      ),
    );
    if (result != 'ok') return;
    final String url = urlCtrl.text.trim();
    final String name = nameCtrl.text.trim().isEmpty
        ? '视频 ${_sources.length + 1}'
        : nameCtrl.text.trim();
    setState(() {
      _sources.insert(
        0,
        TvSource(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: name,
          url: url,
          kind: url.startsWith('file') ? 'local' : 'network',
        ),
      );
    });
    await _persist();
    _snack('片源已添加');
  }

  Future<void> _importM3u() async {
    final TextEditingController textCtrl = TextEditingController();
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AppDialogShell(
        title: '导入 M3U / TXT 列表',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              '粘贴你自己的播放列表内容，格式为 #EXTINF 名称 + 下一行地址。',
              style: TextStyle(fontSize: 13, color: Color(0xFF8E8E93)),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 160,
              child: TextField(
                controller: textCtrl,
                maxLines: null,
                expands: true,
                decoration: const InputDecoration(
                  hintText: '#EXTM3U\n#EXTINF:-1,频道1\nhttps://.../1.m3u8',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          AppSecondaryButton(
            text: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
          AppPrimaryButton(
            text: '导入',
            onPressed: () => Navigator.of(context).pop('ok'),
          ),
        ],
      ),
    );
    if (result != 'ok') return;
    final List<TvSource> parsed = TvRepository.parseM3u(textCtrl.text);
    if (parsed.isEmpty) {
      _snack('没有解析出可播放的地址');
      return;
    }
    setState(() => _sources.insertAll(0, parsed));
    await _persist();
    _snack('已导入 ${parsed.length} 条片源');
  }

  Future<void> _pickLocal() async {
    try {
      final XFile? file =
          await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (file == null) return;
      final String name = file.name.isEmpty ? '本地视频' : file.name;
      setState(() {
        _sources.insert(
          0,
          TvSource(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: name,
            url: file.path,
            kind: 'local',
          ),
        );
      });
      await _persist();
      _snack('本地视频已加入');
    } catch (_) {
      _snack('无法读取视频，请确认已授权相册权限');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      clipBehavior: Clip.none,
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        AppTokens.bottomContentPadding(context),
      ),
      children: <Widget>[
        _actionRow(),
        const SizedBox(height: 8),
        if (_sources.isEmpty) _emptyState() else _sourceList(),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '提示：仅播放你有权访问的视频。App 不内置、不提供任何影视资源或采集站订阅。',
            style: TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
          ),
        ),
      ],
    );
  }

  Widget _actionRow() {
    return Row(
      children: <Widget>[
        Expanded(
          child: AppSecondaryButton(
            text: '视频直链',
            icon: Icons.link,
            onPressed: _addLink,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: AppSecondaryButton(
            text: 'M3U 列表',
            icon: Icons.playlist_play,
            onPressed: _importM3u,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: AppSecondaryButton(
            text: '本地视频',
            icon: Icons.folder_open,
            onPressed: _pickLocal,
          ),
        ),
      ],
    );
  }

  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTokens.accentSoft(context),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.play_circle_outline,
                  size: 38, color: AppTokens.accent(context)),
            ),
            const SizedBox(height: 16),
            Text(
              '还没有片源',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppTokens.primaryText(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '添加视频直链、导入 M3U 列表，或从相册选一个本地视频',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceList() {
    final Map<String, List<TvSource>> groups = <String, List<TvSource>>{};
    for (final TvSource source in _sources) {
      groups.putIfAbsent(source.group, () => <TvSource>[]).add(source);
    }
    final List<Widget> children = <Widget>[];
    for (final MapEntry<String, List<TvSource>> entry in groups.entries) {
      children.add(SectionTitle(title: entry.key, trailing: '${entry.value.length} 条'));
      for (final TvSource source in entry.value) {
        children.add(_sourceCard(source));
        children.add(const SizedBox(height: 10));
      }
    }
    return Column(children: children);
  }

  Widget _sourceCard(TvSource source) {
    final String sub = source.positionMs > 0
        ? '续播 ${_fmtMs(source.positionMs)} · ${source.url.startsWith('http') ? '网络' : '本地'}'
        : (source.isNetwork ? '网络视频' : '本地视频');
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _play(source),
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppTokens.accentSoft(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.play_arrow_rounded,
                  size: 30, color: AppTokens.accent(context)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _play(source),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sub,
                    style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _remove(source),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.delete_outline,
                  size: 20, color: AppTokens.dangerInk(context)),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtMs(int ms) {
    final int total = ms ~/ 1000;
    final int m = total ~/ 60;
    final int s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}
