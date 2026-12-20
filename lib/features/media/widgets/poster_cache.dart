import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../config.dart';

/// 海报图片缓存管理器：LRU 上限由 config 集中配置。
class MediaPosterCache {
  MediaPosterCache._();

  static final CacheManager manager = CacheManager(
    Config(
      'media_poster_cache',
      stalePeriod: MediaConfig.cacheTtl,
      maxNrOfCacheObjects: MediaConfig.imageCacheMaxObjects,
      repo: JsonCacheInfoRepository(databaseName: 'media_poster_cache'),
      fileService: HttpFileService(),
    ),
  );

  static Future<void> clear() => manager.emptyCache();
}
