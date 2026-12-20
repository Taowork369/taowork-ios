import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';
import '../widgets/media_badge.dart';
import '../widgets/media_section_title.dart';
import '../widgets/poster_card.dart';
import 'media_category_page.dart';
import 'media_diagnostics_page.dart';
import 'media_detail_page.dart';
import 'media_poster_wall_page.dart';
import 'media_search_page.dart';
import 'media_source_page.dart';

/// 娱乐 Tab 首页：MM 风格发现区（全出血 Hero + 热播横滑 + 分类网格 + 最新更新）。
class MediaHomePage extends StatefulWidget {
  const MediaHomePage({super.key});

  @override
  State<MediaHomePage> createState() => _MediaHomePageState();
}

class _MediaHomePageState extends State<MediaHomePage> {
  @override
  void initState() {
    super.initState();
    final MediaState state = context.read<MediaState>();
    state.addListener(_onState);
    _lastSearch = state.searchToken;
    _lastWall = state.posterWallToken;
  }

  int _lastSearch = 0;
  int _lastWall = 0;

  void _onState() {
    if (!mounted) return;
    final MediaState state = context.read<MediaState>();
    if (state.searchToken != _lastSearch) {
      _lastSearch = state.searchToken;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaSearchPage(initialQuery: state.pendingSearch),
        ),
      );
    }
    if (state.posterWallToken != _lastWall) {
      _lastWall = state.posterWallToken;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaPosterWallPage(initialTab: state.posterWallTab),
        ),
      );
    }
  }

  @override
  void dispose() {
    context.read<MediaState>().removeListener(_onState);
    super.dispose();
  }

  void _openDetail(MediaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaDetailPage(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<MediaState>(
      builder: (BuildContext context, MediaState state, _) {
        if (state.sources.isEmpty) {
          return _EmptySources(onImport: () => _openSources(context));
        }
        return Scaffold(
          body: RefreshIndicator(
            onRefresh: () => state.loadHome(force: true),
            child: CustomScrollView(
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: _Hero(
                    item: state.homeItems.isEmpty ? null : state.homeItems.first,
                    onPlay: () {
                      if (state.homeItems.isNotEmpty) {
                        _openDetail(state.homeItems.first);
                      }
                    },
                    onSource: () => _openSources(context),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _QuickActions(
                    onSearch: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MediaSearchPage(),
                      ),
                    ),
                    onWall: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MediaPosterWallPage(),
                      ),
                    ),
                    onSources: () => _openSources(context),
                    onDiagnostics: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MediaDiagnosticsPage(),
                      ),
                    ),
                  ),
                ),
                if (state.error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MediaTokens.pageMargin,
                      ),
                      child: Text(
                        state.error!,
                        style: TextStyle(
                          fontSize: MediaTokens.captionSize,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                if (state.homeItems.isNotEmpty ||
                    state.sectionError['hot'] != null)
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const MediaSectionTitle(title: '热播'),
                        if (state.sectionError['hot'] != null)
                          _SectionError(
                            message: state.sectionError['hot']!,
                            loading: state.sectionLoading['hot'] ?? false,
                            onRetry: () => state.retrySection('hot'),
                          ),
                        SizedBox(
                          height: 210,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: MediaTokens.pageMargin,
                            ),
                            itemCount: state.homeItems.length.clamp(0, 20),
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: MediaTokens.s3),
                            itemBuilder: (BuildContext context, int i) =>
                                SizedBox(
                              width: 120,
                              child: PosterTile(
                                item: state.homeItems[i],
                                onTap: () => _openDetail(state.homeItems[i]),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (state.categories.isNotEmpty ||
                    state.sectionError['category'] != null)
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const MediaSectionTitle(title: '分类'),
                        if (state.sectionError['category'] != null)
                          _SectionError(
                            message: state.sectionError['category']!,
                            loading: state.sectionLoading['category'] ?? false,
                            onRetry: () => state.retrySection('category'),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MediaTokens.pageMargin,
                          ),
                          child: Wrap(
                            spacing: MediaTokens.s2,
                            runSpacing: MediaTokens.s2,
                            children: state.categories.map((MediaCategory cat) {
                              return Semantics(
                                button: true,
                                label: cat.name,
                                child: GestureDetector(
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => MediaCategoryPage(
                                        category: cat,
                                        state: state,
                                      ),
                                    ),
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: MediaTokens.s4,
                                      vertical: MediaTokens.s3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: MediaTokens.surface(context),
                                      borderRadius: BorderRadius.circular(
                                        MediaTokens.radiusControl,
                                      ),
                                    ),
                                    child: Text(
                                      cat.name,
                                      style: TextStyle(
                                        fontSize: MediaTokens.captionSize,
                                        color: MediaTokens.text(context),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (state.homeItems.length > 20 ||
                    state.sectionError['latest'] != null)
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const MediaSectionTitle(title: '最新更新'),
                        if (state.sectionError['latest'] != null)
                          _SectionError(
                            message: state.sectionError['latest']!,
                            loading: state.sectionLoading['latest'] ?? false,
                            onRetry: () => state.retrySection('latest'),
                          ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: MediaTokens.pageMargin,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: MediaTokens.s3,
                            mainAxisSpacing: MediaTokens.s3,
                            childAspectRatio: MediaTokens.posterAspect * 0.82,
                          ),
                          itemCount:
                              (state.homeItems.length - 20).clamp(0, 10000),
                          itemBuilder: (BuildContext context, int i) {
                            final MediaItem item = state.homeItems[i + 20];
                            return PosterCard(
                              item: item,
                              showSubtitle: false,
                              onTap: () => _openDetail(item),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openSources(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const MediaSourcePage()),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.item, required this.onPlay, required this.onSource});

  final MediaItem? item;
  final VoidCallback onPlay;
  final VoidCallback onSource;

  @override
  Widget build(BuildContext context) {
    final double top = MediaQuery.of(context).viewPadding.top;
    return SizedBox(
      height: 300 + top,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (item != null && item!.pic.isNotEmpty)
            Positioned.fill(
              child: Image(
                image: NetworkImage(item!.pic),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: MediaTokens.heroGradient,
                  stops: MediaTokens.heroGradientStops,
                ),
              ),
            ),
          ),
          Positioned(
            left: MediaTokens.pageMargin,
            right: MediaTokens.pageMargin,
            bottom: MediaTokens.s6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item?.name ?? 'Tao work 影院',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: MediaTokens.titleSize,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
                if (item?.remarks != null && item!.remarks.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: MediaTokens.s2),
                    child: MediaBadge(text: item!.remarks, outlined: true),
                  ),
                const SizedBox(height: MediaTokens.s3),
                Row(
                  children: <Widget>[
                    Semantics(
                      button: true,
                      label: '立即播放',
                      child: GestureDetector(
                        onTap: onPlay,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MediaTokens.s5,
                            vertical: MediaTokens.s3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(
                              MediaTokens.radiusControl,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(Icons.play_arrow, size: 18, color: Colors.black),
                              SizedBox(width: MediaTokens.s1),
                              Text(
                                '立即播放',
                                style: TextStyle(
                                  fontSize: MediaTokens.captionSize,
                                  color: Colors.black,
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
                      label: '片源管理',
                      child: GestureDetector(
                        onTap: onSource,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MediaTokens.s4,
                            vertical: MediaTokens.s3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(
                              MediaTokens.radiusControl,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Text(
                            '片源',
                            style: TextStyle(
                              fontSize: MediaTokens.captionSize,
                              color: Colors.white,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.onSearch,
    required this.onWall,
    required this.onSources,
    required this.onDiagnostics,
  });

  final VoidCallback onSearch;
  final VoidCallback onWall;
  final VoidCallback onSources;
  final VoidCallback onDiagnostics;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MediaTokens.pageMargin,
        vertical: MediaTokens.s4,
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: _action(context, Icons.search, '搜索', onSearch)),
          const SizedBox(width: MediaTokens.s2),
          Expanded(child: _action(context, Icons.collections, '历史/收藏', onWall)),
          const SizedBox(width: MediaTokens.s2),
          Expanded(child: _action(context, Icons.dns_outlined, '片源', onSources)),
          const SizedBox(width: MediaTokens.s2),
          Expanded(child: _action(context, Icons.info_outline, '诊断', onDiagnostics)),
        ],
      ),
    );
  }

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: MediaTokens.minHit),
          decoration: BoxDecoration(
            color: MediaTokens.surface(context),
            borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 20, color: MediaTokens.accent(context)),
              const SizedBox(height: MediaTokens.s1),
              Text(
                label,
                style: TextStyle(
                  fontSize: MediaTokens.microSize,
                  color: MediaTokens.secondaryText(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptySources extends StatelessWidget {
  const _EmptySources({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MediaTokens.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.movie_outlined, size: 56, color: MediaTokens.secondaryText(context)),
            const SizedBox(height: MediaTokens.s4),
            Text(
              '还没有片源',
              style: TextStyle(fontSize: MediaTokens.sectionSize, color: MediaTokens.text(context)),
            ),
            const SizedBox(height: MediaTokens.s2),
            Text(
              '导入一个 MacCms 采集站地址即可开始浏览',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: MediaTokens.captionSize, color: MediaTokens.secondaryText(context)),
            ),
            const SizedBox(height: MediaTokens.s6),
            Semantics(
              button: true,
              label: '导入片源',
              child: GestureDetector(
                onTap: onImport,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MediaTokens.s6,
                    vertical: MediaTokens.s3,
                  ),
                  decoration: BoxDecoration(
                    color: MediaTokens.accent(context),
                    borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
                  ),
                  child: const Text(
                    '导入片源',
                    style: TextStyle(
                      fontSize: MediaTokens.bodySize,
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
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

/// 分区局部错误条：只影响本分区，带重试，不拖垮整页。
class _SectionError extends StatelessWidget {
  const _SectionError({
    required this.message,
    required this.loading,
    required this.onRetry,
  });

  final String message;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MediaTokens.pageMargin,
        vertical: MediaTokens.s2,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: MediaTokens.microSize,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          const SizedBox(width: MediaTokens.s2),
          Semantics(
            button: true,
            label: '重试',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: loading ? null : onRetry,
              child: Padding(
                padding: const EdgeInsets.all(MediaTokens.s2),
                child: loading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: MediaTokens.accent(context),
                        ),
                      )
                    : Text(
                        '重试',
                        style: TextStyle(
                          fontSize: MediaTokens.captionSize,
                          color: MediaTokens.accent(context),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
