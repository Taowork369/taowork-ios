import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../config.dart';
import '../core/models.dart';
import '../theme/media_tokens.dart';
import 'media_badge.dart';
import 'poster_cache.dart';

/// 统一海报卡片：唯一尺寸/比例来源（2:3）。
/// 磁盘缓存 + 骨架占位 + 失败兜底；缓存宽度按渲染尺寸传入，避免大图下载。
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.item,
    required this.onTap,
    this.cacheWidth = MediaConfig.posterCacheWidth,
    this.showSubtitle = true,
    this.hero = false,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final int cacheWidth;
  final bool showSubtitle;
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final double radius = hero ? MediaTokens.radiusCard : MediaTokens.radiusSmall;
    return Semantics(
      button: true,
      label: '${item.name}${item.remarks.isEmpty ? '' : '，${item.remarks}'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: AspectRatio(
                aspectRatio: MediaTokens.posterAspect,
                child: _posterImage(context, item.pic, cacheWidth),
              ),
            ),
            if (item.remarks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: MediaTokens.s1),
                child: MediaBadge(text: item.remarks),
              ),
            if (showSubtitle) ...<Widget>[
              const SizedBox(height: MediaTokens.s2),
              Text(
                item.name,
                maxLines: hero ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: hero ? MediaTokens.bodySize : MediaTokens.captionSize,
                  fontWeight: FontWeight.w500,
                  color: MediaTokens.text(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 紧凑海报块（热播横滑 / 分类网格 / 海报墙）：图片上叠标题与备注角标。
class PosterTile extends StatelessWidget {
  const PosterTile({
    super.key,
    required this.item,
    required this.onTap,
    this.width = 120,
    this.cacheWidth = MediaConfig.posterCacheWidth,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final double width;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: item.name,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MediaTokens.radiusSmall),
            child: AspectRatio(
              aspectRatio: MediaTokens.posterAspect,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _posterImage(context, item.pic, cacheWidth),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: MediaTokens.posterGradient,
                          stops: MediaTokens.posterGradientStops,
                        ),
                      ),
                    ),
                  ),
                  if (item.remarks.isNotEmpty)
                    Positioned(
                      top: MediaTokens.s1,
                      left: MediaTokens.s1,
                      child: MediaBadge(text: item.remarks, compact: true),
                    ),
                  Positioned(
                    left: MediaTokens.s1,
                    bottom: MediaTokens.s1,
                    right: MediaTokens.s1,
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: MediaTokens.captionSize,
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _posterImage(BuildContext context, String url, int cacheWidth) {
  if (url.isEmpty) {
    return Center(
      child: Icon(
        Icons.movie_outlined,
        size: 32,
        color: MediaTokens.secondaryText(context),
      ),
    );
  }
  return CachedNetworkImage(
    imageUrl: url,
    memCacheWidth: cacheWidth,
    cacheManager: MediaPosterCache.manager,
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    placeholder: (_, __) => Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: MediaTokens.secondaryText(context),
        ),
      ),
    ),
    errorWidget: (_, __, ___) => Center(
      child: Icon(
        Icons.broken_image_outlined,
        size: 32,
        color: MediaTokens.secondaryText(context),
      ),
    ),
  );
}
