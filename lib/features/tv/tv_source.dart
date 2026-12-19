import 'dart:convert';

import '../../core/storage.dart';

/// 一条片源：可以是网络直链（m3u8/mp4）、M3U 列表里的频道，或本地视频文件。
class TvSource {
  TvSource({
    required this.id,
    required this.name,
    required this.url,
    required this.kind,
    this.group = '默认',
    this.positionMs = 0,
  });

  final String id;
  final String name;
  final String url;
  /// 'network' 网络直链 / 'local' 本地文件。
  final String kind;
  final String group;
  /// 续播位置（毫秒）。
  final int positionMs;

  bool get isNetwork => kind == 'network';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'url': url,
        'kind': kind,
        'group': group,
        'positionMs': positionMs,
      };

  factory TvSource.fromJson(Map<String, dynamic> json) => TvSource(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '未命名').toString(),
        url: (json['url'] ?? '').toString(),
        kind: (json['kind'] ?? 'network').toString(),
        group: (json['group'] ?? '默认').toString(),
        positionMs: (json['positionMs'] is num)
            ? (json['positionMs'] as num).toInt()
            : 0,
      );

  TvSource copyWithPosition(int ms) => TvSource(
        id: id,
        name: name,
        url: url,
        kind: kind,
        group: group,
        positionMs: ms,
      );
}

/// 片源仓库：全部落在本地 SharedPreferences，只读用户自己导入的源。
class TvRepository {
  static List<TvSource> load() {
    final List<Map<String, dynamic>> rows =
        Storage.getJsonList(StorageKeys.tvSources);
    return rows.map((Map<String, dynamic> row) {
      final String url = (row['url'] ?? '').toString();
      final String kind = (row['kind'] ?? 'network').toString();
      return TvSource(
        id: (row['id'] ?? TvRepository._idFor(url)).toString(),
        name: (row['name'] ?? _nameFromUrl(url)).toString(),
        url: url,
        kind: kind,
        group: (row['group'] ?? '默认').toString(),
        positionMs: (row['positionMs'] is num)
            ? (row['positionMs'] as num).toInt()
            : 0,
      );
    }).toList();
  }

  static Future<void> save(List<TvSource> sources) async {
    await Storage.setJsonList(
      StorageKeys.tvSources,
      sources.map((TvSource s) => s.toJson()).toList(),
    );
  }

  static String _idFor(String url) =>
      's_' + utf8.encode(url).fold<int>(0, (int a, int b) => (a * 31 + b) & 0x7fffffff).toString();

  static String _nameFromUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return '未命名';
    final String last = uri.pathSegments.isEmpty ? '视频' : uri.pathSegments.last;
    return last.isEmpty ? '视频' : last;
  }

  /// 解析 M3U / TXT 播放列表：#EXTINF 作为名称，非 # 开头的行作为地址。
  /// 兼容带 BOM、CRLF、以及 #EXTGRP 分组。
  static List<TvSource> parseM3u(String text, {String sourceName = 'M3U'}) {
    final List<TvSource> result = <TvSource>[];
    String pendingName = '';
    String group = '默认';
    int index = 0;
    final List<String> lines = text
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\r?\n'));
    for (final String raw in lines) {
      final String line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final int comma = line.indexOf(',');
        pendingName = comma >= 0 ? line.substring(comma + 1).trim() : '';
      } else if (line.startsWith('#EXTGRP:')) {
        group = line.substring(8).trim();
        if (group.isEmpty) group = '默认';
      } else if (line.startsWith('#')) {
        continue;
      } else {
        final String url = line;
        final Uri? uri = Uri.tryParse(url);
        final bool plausible = uri != null &&
            (uri.hasScheme) &&
            (url.startsWith('http') || url.startsWith('file'));
        if (!plausible) continue;
        index += 1;
        result.add(TvSource(
          id: _idFor(url),
          name: pendingName.isEmpty ? '$sourceName $index' : pendingName,
          url: url,
          kind: url.startsWith('file') ? 'local' : 'network',
          group: group,
        ));
        pendingName = '';
      }
    }
    return result;
  }
}
