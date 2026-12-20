/// 媒体模块集中配置。所有超时 / UA / 并发 / TTL / 缓存上限在此，业务页面不硬编码。
library;

class MediaConfig {
  MediaConfig._();

  /// 站点兼容性最好的 UA（沿用旧模块已验证值）。
  static const String userAgent = 'okhttp/3.12.13';
  /// 快速失败：连接 2.5s / 读取 6s，失败立即降级本地缓存（不再长时间转圈）。
  static const Duration connectTimeout = Duration(milliseconds: 2500);
  static const Duration readTimeout = Duration(seconds: 6);
  static const Duration probeTimeout = Duration(seconds: 2);

  /// 首页分类 / 搜索并发上限。
  static const int maxConcurrent = 4;

  /// JSON 结果 stale-while-revalidate 有效期。
  static const Duration cacheTtl = Duration(minutes: 15);

  /// media_cache 最多保留的 JSON 条目数（超出按时间淘汰）。
  static const int maxCacheEntries = 300;

  /// 图片缓存上限（交给 cached_network_image 的 CacheManager）。
  static const int imageCacheMaxObjects = 200;
  static const int imageCacheMaxBytes = 64 * 1024 * 1024;

  /// 海报降采样目标宽度（dp → px 由调用方按 devicePixelRatio 决定）。
  static const int posterCacheWidth = 360;
  static const int heroCacheWidth = 1200;
  static const int detailCacheWidth = 1200;

  /// 存储键：只允许 media_ 前缀。
  static const String kSources = 'media_sources';
  static const String kHistory = 'media_history';
  static const String kFavorites = 'media_favorites';
  static const String kCache = 'media_cache';
  static const String kMigrationVersion = 'media_migration_version';
  static const String kMigrationError = 'media_migration_error';

  /// 旧键：只读迁移，不写回。
  static const String oldSources = 'tv_sources';
  static const String oldMaccmsSites = 'tv_maccms_sites';
  static const String oldLiveUrls = 'tv_live_urls';
  static const String oldHistory = 'tv_history';
}
