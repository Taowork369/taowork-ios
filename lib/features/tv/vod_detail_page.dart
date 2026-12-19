import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'player_page.dart';
import 'tv_source.dart';

/// 影视详情页：简介 + 多线路选集 + 跳播放器。
class VodDetailPage extends StatefulWidget {
  const VodDetailPage({
    super.key,
    required this.site,
    required this.item,
  });

  final MaccmsSite site;
  final VodItem item;

  @override
  State<VodDetailPage> createState() => _VodDetailPageState();
}

class _VodDetailPageState extends State<VodDetailPage> {
  VodDetail? _detail;
  String? _error;
  bool _loading = true;
  int _line = 0;
  final Map<String, int> _progress = <String, int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final VodDetail d =
          await Maccms.detail(widget.site, widget.item.id);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _loading = false;
        if (d.lines.isEmpty) _error = '该片源没有返回可播放线路';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '详情加载失败：$e';
      });
    }
  }

  void _play(VodEpisode ep) {
    final String key = '${widget.item.id}_${_line}_${ep.name}';
    final int resume = _progress[key] ?? 0;
    final TvSource source = TvSource(
      id: key,
      name: '${widget.item.name} · ${ep.name}',
      url: ep.url,
      kind: 'network',
      group: _detail?.lines[_line].name ?? '点播',
      positionMs: resume,
    );
    Navigator.of(context)
        .push<TvSource>(
      MaterialPageRoute<TvSource>(
        builder: (BuildContext context) => PlayerPage(source: source),
      ),
    )
        .then((TvSource? updated) {
      if (updated == null || !mounted) return;
      setState(() => _progress[key] = updated.positionMs);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTokens.isDark(context)
          ? AppTokens.darkBackground
          : AppTokens.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppTokens.primaryText(context),
          ),
        ),
        iconTheme: IconThemeData(color: AppTokens.primaryText(context)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : _content(),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 44, color: AppTokens.secondary(context)),
            const SizedBox(height: 12),
            Text(
              _error ?? '加载失败',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: AppTokens.secondary(context)),
            ),
            const SizedBox(height: 16),
            AppSecondaryButton(text: '重试', onPressed: () {
              setState(() {
                _loading = true;
                _error = null;
              });
              _load();
            }),
          ],
        ),
      ),
    );
  }

  Widget _content() {
    final VodDetail d = _detail!;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.of(context).viewPadding.bottom + 32,
      ),
      children: <Widget>[
        _hero(d),
        const SizedBox(height: 16),
        if (d.lines.length > 1) ...<Widget>[
          AppSegmented<int>(
            values: List<int>.generate(d.lines.length, (int i) => i),
            labels: d.lines.map((VodPlayLine l) => l.name).toList(),
            groupValue: _line.clamp(0, d.lines.length - 1),
            onChanged: (int v) => setState(() => _line = v),
          ),
          const SizedBox(height: 14),
        ],
        SectionTitle(
          title: '选集',
          trailing: '${d.lines[_line].episodes.length} 集',
        ),
        const SizedBox(height: 8),
        _episodeGrid(d.lines[_line].episodes),
      ],
    );
  }

  Widget _hero(VodDetail d) {
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 104,
              height: 148,
              child: d.pic.isNotEmpty
                  ? Image.network(
                      d.pic,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _posterPlaceholder(),
                      loadingBuilder: (BuildContext context, Widget child,
                          ImageChunkEvent? progress) {
                        if (progress == null) return child;
                        return _posterPlaceholder();
                      },
                    )
                  : _posterPlaceholder(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  d.name.isNotEmpty ? d.name : widget.item.name,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                if (d.remarks.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    d.remarks,
                    style: TextStyle(fontSize: 13, color: AppTokens.accentInk(context)),
                  ),
                ],
                if (d.content.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    d.content,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.5, color: AppTokens.secondary(context)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _posterPlaceholder() => Container(
        color: AppTokens.softFill(context),
        alignment: Alignment.center,
        child: Icon(Icons.movie_outlined, size: 34, color: AppTokens.secondary(context)),
      );

  Widget _episodeGrid(List<VodEpisode> episodes) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: episodes.map((VodEpisode ep) {
        final bool watched = (_progress['${widget.item.id}_${_line}_${ep.name}'] ?? 0) > 0;
        return SizedBox(
          width: 68,
          height: 40,
          child: Pressable(
            onTap: () => _play(ep),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: watched
                    ? AppTokens.accentSoft(context)
                    : AppTokens.softFill(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTokens.hairline(context),
                  width: 0.5,
                ),
              ),
              child: Text(
                ep.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: watched
                      ? AppTokens.accentInk(context)
                      : AppTokens.primaryText(context),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
