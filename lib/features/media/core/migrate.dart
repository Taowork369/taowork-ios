import '../../../core/storage.dart';
import '../config.dart';
import 'models.dart';

/// 旧 tv_* 数据一次性只读迁移到 media_*。
/// 带版本号与失败回退：校验通过前保留旧键；旧键只读不删。
class MediaMigrate {
  MediaMigrate._();
  static final MediaMigrate instance = MediaMigrate._();

  static const int _version = 1;

  /// 返回迁移摘要，供日志与用户可见提示。
  Future<Map<String, dynamic>> run() async {
    final int done = Storage.getInt(MediaConfig.kMigrationVersion, fallback: 0);
    if (done >= _version) {
      return <String, dynamic>{'skipped': true, 'version': done};
    }

    final List<MediaSource> sources = <MediaSource>[];
    final List<String> seen = <String>[];

    // tv_sources：网络直链 / 本地视频 → MediaSource（api 作为可访问地址）
    for (final Map<String, dynamic> row
        in Storage.getJsonList(MediaConfig.oldSources)) {
      final String url = (row['url'] ?? '').toString();
      if (url.isEmpty || seen.contains(url)) continue;
      seen.add(url);
      sources.add(MediaSource(
        id: (row['id'] ?? 'old_${seen.length}').toString(),
        name: (row['name'] ?? '旧片源').toString(),
        api: url,
      ));
    }

    // tv_maccms_sites：采集站 → MediaSource
    for (final Map<String, dynamic> row
        in Storage.getJsonList(MediaConfig.oldMaccmsSites)) {
      final String api = (row['api'] ?? '').toString();
      if (api.isEmpty || seen.contains(api)) continue;
      seen.add(api);
      sources.add(MediaSource(
        id: (row['key'] ?? 'site_${seen.length}').toString(),
        name: (row['name'] ?? '采集站').toString(),
        api: api,
      ));
    }

    // tv_live_urls：直播源地址列表（JSON 字符串数组）
    final List<HistoryEntry> history = <HistoryEntry>[];
    final Object? liveRaw = Storage.getJson(MediaConfig.oldLiveUrls);
    if (liveRaw is List) {
      for (final Object? url in liveRaw) {
        final String u = url.toString();
        if (u.isEmpty || seen.contains(u)) continue;
        seen.add(u);
        sources.add(MediaSource(
          id: 'live_${seen.length}',
          name: '直播 ${seen.length}',
          api: u,
        ));
      }
    }

    // tv_history → media_history
    for (final Map<String, dynamic> row
        in Storage.getJsonList(MediaConfig.oldHistory)) {
      final String id = (row['id'] ?? '').toString();
      if (id.isEmpty) continue;
      history.add(HistoryEntry(
        id: id,
        name: (row['name'] ?? '未命名').toString(),
        pic: (row['pic'] ?? '').toString(),
        category: (row['category'] ?? '').toString(),
        episode: (row['episode'] ?? '').toString(),
        updatedAt: DateTime.tryParse((row['updatedAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0),
      ));
    }

    // 校验：空数据不算失败，但格式异常必须回退
    final bool sourcesValid = sources.every((MediaSource s) => s.api.isNotEmpty);
    final bool historyValid = history.every((HistoryEntry e) => e.id.isNotEmpty);
    if (!sourcesValid || !historyValid) {
      const String reason = '旧数据校验失败，已保留原键，下次启动重试';
      await Storage.setString(MediaConfig.kMigrationError, reason);
      return <String, dynamic>{
        'ok': false,
        'message': reason,
        'sources': sources.length,
        'history': history.length,
      };
    }

    // 校验通过才写新键（media_*），旧键保持不动
    await Storage.setJsonList(
      MediaConfig.kSources,
      sources.map((MediaSource s) => s.toJson()).toList(),
    );
    await Storage.setJsonList(
      MediaConfig.kHistory,
      history.map((HistoryEntry e) => e.toJson()).toList(),
    );
    await Storage.setInt(MediaConfig.kMigrationVersion, _version);
    await Storage.setString(MediaConfig.kMigrationError, '');

    return <String, dynamic>{
      'ok': true,
      'version': _version,
      'sources': sources.length,
      'history': history.length,
    };
  }
}
