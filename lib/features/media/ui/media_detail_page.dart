import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';
import '../widgets/media_badge.dart';
import '../widgets/media_section_title.dart';
import '../widgets/media_segmented_bar.dart';
import '../widgets/poster_cache.dart';
import '../widgets/poster_card.dart';
import 'media_player_page.dart';

/// 详情页：海报头图（高清）+ 简介折叠 + 元信息 + 选集线路 + 相关推荐。
class MediaDetailPage extends StatefulWidget {
  const MediaDetailPage({super.key, required this.item});

  final MediaItem item;

  @override
  State<MediaDetailPage> createState() => _MediaDetailPageState();
}

class _MediaDetailPageState extends State<MediaDetailPage> {
  MediaDetail? _detail;
  bool _loading = true;
  bool _expanded = false;
  int _line = 0;
  int _episode = 0;
  bool _isFav = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final MediaState state = context.read<MediaState>();
    final MediaDetail? d = await state.detail(widget.item.id);
    if (!mounted) return;
    setState(() {
      _detail = d;
      _loading = false;
      _isFav = state.favoriteIds.contains(widget.item.id);
    });
    await state.recordHistory(widget.item);
  }

  void _play() {
    final MediaDetail? d = _detail;
    if (d == null || d.lines.isEmpty) return;
    final MediaPlayLine line = d.lines[_line.clamp(0, d.lines.length - 1)];
    if (line.episodes.isEmpty) return;
    final MediaEpisode ep = line.episodes[_episode.clamp(0, line.episodes.length - 1)];
    final MediaState state = context.read<MediaState>();
    state.requestPlay(ep.url, title: '${d.name} · ${ep.name}');
    unawaited(state.recordHistory(widget.item, episode: ep.name));
    final Map<String, String> episodes = <String, String>{};
    for (final MediaEpisode e in line.episodes) {
      episodes[e.name] = e.url;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaPlayerPage(
          url: ep.url,
          title: '${d.name} · ${ep.name}',
          episodes: episodes,
          sourceId: state.activeSourceId,
        ),
      ),
    );
  }

  Future<void> _toggleFav() async {
    final bool added =
        await context.read<MediaState>().toggleFavorite(widget.item.id);
    if (!mounted) return;
    setState(() => _isFav = added);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(added ? '已收藏' : '已取消收藏')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MediaDetail? d = _detail;
    final String pic = (d != null && d.pic.isNotEmpty) ? d.pic : widget.item.pic;
    final double top = MediaQuery.of(context).viewPadding.top;

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            expandedHeight: 300 + top,
            pinned: true,
            backgroundColor: MediaTokens.scrim(context),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (pic.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: pic,
                      cacheManager: MediaPosterCache.manager,
                      memCacheWidth: MediaConfig.detailCacheWidth,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: MediaTokens.detailGradient,
                          stops: MediaTokens.detailGradientStops,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(MediaTokens.pageMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    (d?.name ?? widget.item.name),
                    style: const TextStyle(
                      fontSize: MediaTokens.titleSize,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: MediaTokens.s2),
                  Wrap(
                    spacing: MediaTokens.s2,
                    children: <Widget>[
                      if (d?.year != null && d!.year.isNotEmpty)
                        MediaBadge(text: d.year, outlined: true),
                      if (d?.area != null && d!.area.isNotEmpty)
                        MediaBadge(text: d.area, outlined: true),
                      if ((d?.remarks ?? widget.item.remarks).isNotEmpty)
                        MediaBadge(text: d?.remarks ?? widget.item.remarks, outlined: true),
                    ],
                  ),
                  const SizedBox(height: MediaTokens.s4),
                  Row(
                    children: <Widget>[
                      Semantics(
                        button: true,
                        label: '立即播放',
                        child: GestureDetector(
                          onTap: _play,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: MediaTokens.s6,
                              vertical: MediaTokens.s3,
                            ),
                            decoration: BoxDecoration(
                              color: MediaTokens.accent(context),
                              borderRadius: BorderRadius.circular(
                                MediaTokens.radiusControl,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(Icons.play_arrow, size: 18, color: Colors.white),
                                SizedBox(width: MediaTokens.s1),
                                Text(
                                  '立即播放',
                                  style: TextStyle(
                                    fontSize: MediaTokens.bodySize,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: MediaTokens.s3),
                      Semantics(
                        button: true,
                        label: _isFav ? '取消收藏' : '收藏',
                        child: GestureDetector(
                          onTap: _toggleFav,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: MediaTokens.minHit,
                              minHeight: MediaTokens.minHit,
                            ),
                            decoration: BoxDecoration(
                              color: MediaTokens.surface(context),
                              borderRadius: BorderRadius.circular(
                                MediaTokens.radiusControl,
                              ),
                            ),
                            child: Icon(
                              _isFav ? Icons.favorite : Icons.favorite_border,
                              color: _isFav ? MediaTokens.accent(context) : MediaTokens.text(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(MediaTokens.s6),
                      child: CircularProgressIndicator(),
                    )
                  else ...<Widget>[
                    const SizedBox(height: MediaTokens.s5),
                    _Synopsis(
                      text: d?.content ?? '暂无简介',
                      expanded: _expanded,
                      onToggle: () => setState(() => _expanded = !_expanded),
                    ),
                    if (d?.actor != null && d!.actor.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: MediaTokens.s3),
                        child: Text(
                          '主演：${d.actor}',
                          style: TextStyle(
                            fontSize: MediaTokens.captionSize,
                            color: MediaTokens.secondaryText(context),
                          ),
                        ),
                      ),
                    if (d?.director != null && d!.director.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: MediaTokens.s1),
                        child: Text(
                          '导演：${d.director}',
                          style: TextStyle(
                            fontSize: MediaTokens.captionSize,
                            color: MediaTokens.secondaryText(context),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (d != null && d.lines.isNotEmpty) ...<Widget>[
            SliverToBoxAdapter(
              child: MediaSegmentedBar(
                labels: d.lines.map((MediaPlayLine l) => l.name).toList(),
                selected: _line,
                onChanged: (int i) => setState(() {
                  _line = i;
                  _episode = 0;
                }),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: MediaTokens.pageMargin,
              ),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  crossAxisSpacing: MediaTokens.s2,
                  mainAxisSpacing: MediaTokens.s2,
                  childAspectRatio: 1.5,
                ),
                delegate: SliverChildBuilderDelegate(
                  (BuildContext context, int i) {
                    final MediaEpisode ep =
                        d.lines[_line.clamp(0, d.lines.length - 1)].episodes[i];
                    final bool active = i == _episode;
                    return Semantics(
                      button: true,
                      selected: active,
                      label: ep.name,
                      child: GestureDetector(
                        onTap: () => setState(() => _episode = i),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active
                                ? MediaTokens.accent(context)
                                : MediaTokens.surface(context),
                            borderRadius: BorderRadius.circular(
                              MediaTokens.radiusSmall,
                            ),
                          ),
                          child: Text(
                            ep.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: MediaTokens.microSize,
                              color: active
                                  ? Colors.white
                                  : MediaTokens.text(context),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                  childCount:
                      d.lines[_line.clamp(0, d.lines.length - 1)].episodes.length,
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const MediaSectionTitle(title: '相关推荐'),
                SizedBox(
                  height: 190,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: MediaTokens.pageMargin,
                    ),
                    itemCount:
                        context.read<MediaState>().homeItems.length.clamp(0, 12),
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: MediaTokens.s3),
                    itemBuilder: (BuildContext context, int i) {
                      final MediaItem rel =
                          context.read<MediaState>().homeItems[i];
                      return SizedBox(
                        width: 110,
                        child: PosterCard(
                          item: rel,
                          showSubtitle: false,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MediaDetailPage(item: rel),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: MediaTokens.s8)),
        ],
      ),
    );
  }
}

class _Synopsis extends StatelessWidget {
  const _Synopsis({
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: expanded ? '收起简介' : '展开简介',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              text,
              maxLines: expanded ? null : 3,
              overflow: expanded ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: MediaTokens.bodySize,
                color: MediaTokens.text(context),
                height: 1.4,
              ),
            ),
            const SizedBox(height: MediaTokens.s1),
            Text(
              expanded ? '收起' : '展开',
              style: TextStyle(
                fontSize: MediaTokens.captionSize,
                color: MediaTokens.accent(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
