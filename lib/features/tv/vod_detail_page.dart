import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'playback_support.dart';
import 'player_page.dart';
import 'tv_library.dart';
import 'tv_source.dart';

/// 影视详情页：简介 + 标签 + 多线路选集 + 不支持格式屏蔽 + 收藏 + 跳播放器。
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
  int _hiddenCount = 0;
  bool _favorite = false;
  final Map<String, int> _progress = <String, int>{};

  String get _itemId => '${widget.site.key}_${widget.item.id}';

  @override
  void initState() {
    super.initState();
    _favorite = TvLibrary.isFavorite(_itemId);
    _load();
  }

  Future<void> _load() async {
    try {
      final VodDetail d =
          await Maccms.detail(widget.site, widget.item.id);
      if (!mounted) return;
      int hidden = 0;
      for (final VodPlayLine line in d.lines) {
        for (final VodEpisode ep in line.episodes) {
          if (!PlaybackSupport.supports(ep.url)) hidden++;
        }
      }
      setState(() {
        _detail = d;
        _loading = false;
        _hiddenCount = hidden;
        if (_visibleLines(d).isEmpty) {
          _error = hidden > 0
              ? '全部线路均为当前 iPhone 不支持的格式（$hidden 条已屏蔽）'
              : '该片源没有返回可播放线路';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '详情加载失败：$e';
      });
    }
  }

  List<VodPlayLine> _visibleLines(VodDetail d) {
    final List<VodPlayLine> lines = <VodPlayLine>[];
    for (final VodPlayLine line in d.lines) {
      final List<VodEpisode> eps = line.episodes
          .where((VodEpisode ep) => PlaybackSupport.supports(ep.url))
          .toList();
      if (eps.isNotEmpty) {
        lines.add(VodPlayLine(name: line.name, episodes: eps));
      }
    }
    return lines;
  }

  TvLibraryItem _libraryItem({int positionMs = 0}) {
    final VodDetail? d = _detail;
    return TvLibraryItem(
      id: _itemId,
      name: d?.name ?? widget.item.name,
      vid: widget.item.id,
      siteKey: widget.site.key,
      siteName: widget.site.name,
      pic: d?.pic ?? widget.item.pic,
      category: d?.category ?? widget.item.category,
      year: d?.year ?? widget.item.year,
      area: d?.area ?? widget.item.area,
      tag: d?.tag ?? widget.item.tag,
      positionMs: positionMs,
    );
  }

  void _play(VodEpisode ep) {
    final VodDetail? d = _detail;
    if (d == null) return;
    if (!PlaybackSupport.supports(ep.url)) {
      _snack(PlaybackSupport.reason(ep.url));
      return;
    }
    final String key = '${widget.item.id}_${_line}_${ep.name}';
    final int resume = _progress[key] ?? 0;
    final List<VodPlayLine> lines = _visibleLines(d);
    final int lineIndex = _line.clamp(0, lines.length - 1).toInt();
    final TvSource source = TvSource(
      id: key,
      name: '${widget.item.name} · ${ep.name}',
      url: ep.url,
      kind: 'network',
      group: lines[lineIndex].name,
      positionMs: resume,
    );
    final List<TvSource> alternates = <TvSource>[];
    for (final VodPlayLine line in _visibleLines(d)) {
      for (final VodEpisode alt in line.episodes) {
        if (alt.url == ep.url) continue;
        if (alternates.length >= 8) break;
        alternates.add(TvSource(
          id: '${widget.item.id}_${line.name}_${alt.name}',
          name: '${widget.item.name} · ${alt.name}',
          url: alt.url,
          kind: 'network',
          group: line.name,
        ));
      }
    }
    unawaited(TvLibrary.upsertHistory(_libraryItem(positionMs: resume)));
    Navigator.of(context)
        .push<TvSource>(
      MaterialPageRoute<TvSource>(
        builder: (BuildContext context) => PlayerPage(
          source: source,
          alternates: alternates,
        ),
      ),
    )
        .then((TvSource? updated) {
      if (updated == null || !mounted) return;
      setState(() => _progress[key] = updated.positionMs);
      unawaited(TvLibrary.upsertHistory(_libraryItem(positionMs: updated.positionMs)));
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleFavorite() async {
    final bool now = await TvLibrary.toggleFavorite(_libraryItem());
    if (!mounted) return;
    setState(() => _favorite = now);
    _snack(now ? '已加入收藏' : '已取消收藏');
  }

  @override
  Widget build(BuildContext context) {
    final Color background = AppTokens.isDark(context)
        ? AppTokens.darkBackground
        : AppTokens.lightBackground;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: background,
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
        actions: <Widget>[
          IconButton(
            tooltip: _favorite ? '取消收藏' : '收藏',
            icon: Icon(
              _favorite ? Icons.favorite : Icons.favorite_border,
              color: _favorite ? AppTokens.danger : null,
            ),
            onPressed: _toggleFavorite,
          ),
        ],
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
    final List<VodPlayLine> lines = _visibleLines(d);
    final int lineIndex = _line.clamp(0, lines.length - 1);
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
        if (_hiddenCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '已按机型屏蔽 $_hiddenCount 条不支持的线路（${PlaybackSupport.description}）',
              style: TextStyle(fontSize: 11, color: AppTokens.secondary(context)),
            ),
          ),
        if (lines.length > 1) ...<Widget>[
          AppSegmented<int>(
            values: List<int>.generate(lines.length, (int i) => i),
            labels: lines.map((VodPlayLine l) => l.name).toList(),
            groupValue: lineIndex,
            onChanged: (int v) => setState(() => _line = v),
          ),
          const SizedBox(height: 14),
        ],
        SectionTitle(
          title: '选集',
          trailing: '${lines[lineIndex].episodes.length} 集',
        ),
        const SizedBox(height: 8),
        _episodeGrid(lines[lineIndex].episodes),
      ],
    );
  }

  Widget _hero(VodDetail d) {
    final List<String> tags = <String>[
      d.category,
      d.year,
      d.area,
      d.tag,
    ].where((String s) => s.trim().isNotEmpty).toList();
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
                      cacheWidth: 208,
                      cacheHeight: 296,
                      errorBuilder: (_, __, ___) => _posterPlaceholder(),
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
                if (tags.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: tags.map((String s) => _tag(s)).toList(),
                  ),
                ],
                if (d.remarks.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    d.remarks,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTokens.accentInk(context),
                    ),
                  ),
                ],
                if (d.content.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    d.content,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppTokens.secondary(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppTokens.accentSoft(context),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: AppTokens.accentInk(context)),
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
        final bool watched =
            (_progress['${widget.item.id}_${_line}_${ep.name}'] ?? 0) > 0;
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
