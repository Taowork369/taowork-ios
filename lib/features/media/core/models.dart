/// 媒体模块数据模型。与 AppState / report / schedule 完全隔离。
library;

/// 采集站点（只由用户导入，不内置任何站点地址）。
class MediaSource {
  MediaSource({
    required this.id,
    required this.name,
    required this.api,
    this.searchable = true,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String api;
  final bool searchable;
  final bool enabled;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'api': api,
        'searchable': searchable,
        'enabled': enabled,
      };

  factory MediaSource.fromJson(Map<String, dynamic> j) => MediaSource(
        id: (j['id'] ?? j['key'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        api: (j['api'] ?? j['url'] ?? '').toString(),
        searchable: j['searchable'] == 1 || j['searchable'] == true,
        enabled: j['enabled'] == null || j['enabled'] == true,
      );
}

/// 分类。
class MediaCategory {
  MediaCategory({required this.id, required this.name});
  final String id;
  final String name;

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'name': name};
  factory MediaCategory.fromJson(Map<String, dynamic> j) => MediaCategory(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '全部').toString(),
      );
}

/// 海报卡片条目。
class MediaItem {
  MediaItem({
    required this.id,
    required this.name,
    this.pic = '',
    this.remarks = '',
    this.category = '',
    this.year = '',
    this.area = '',
  });

  final String id;
  final String name;
  final String pic;
  final String remarks;
  final String category;
  final String year;
  final String area;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'pic': pic,
        'remarks': remarks,
        'category': category,
        'year': year,
        'area': area,
      };

  factory MediaItem.fromJson(Map<String, dynamic> j) => MediaItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        pic: (j['pic'] ?? '').toString(),
        remarks: (j['remarks'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        year: (j['year'] ?? '').toString(),
        area: (j['area'] ?? '').toString(),
      );
}

/// 单集。
class MediaEpisode {
  MediaEpisode({required this.name, required this.url});
  final String name;
  final String url;

  Map<String, dynamic> toJson() => <String, dynamic>{'name': name, 'url': url};
  factory MediaEpisode.fromJson(Map<String, dynamic> j) => MediaEpisode(
        name: (j['name'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
      );
}

/// 一条播放线路。
class MediaPlayLine {
  MediaPlayLine({required this.name, required this.episodes});
  final String name;
  final List<MediaEpisode> episodes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'episodes': episodes.map((e) => e.toJson()).toList(),
      };
  factory MediaPlayLine.fromJson(Map<String, dynamic> j) => MediaPlayLine(
        name: (j['name'] ?? '线路').toString(),
        episodes: ((j['episodes'] as List?) ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => MediaEpisode.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// 详情。
class MediaDetail {
  MediaDetail({
    required this.id,
    required this.name,
    this.pic = '',
    this.content = '',
    this.remarks = '',
    this.category = '',
    this.year = '',
    this.area = '',
    this.actor = '',
    this.director = '',
    required this.lines,
  });

  final String id;
  final String name;
  final String pic;
  final String content;
  final String remarks;
  final String category;
  final String year;
  final String area;
  final String actor;
  final String director;
  final List<MediaPlayLine> lines;

  MediaItem toItem() => MediaItem(
        id: id,
        name: name,
        pic: pic,
        remarks: remarks,
        category: category,
        year: year,
        area: area,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'pic': pic,
        'content': content,
        'remarks': remarks,
        'category': category,
        'year': year,
        'area': area,
        'actor': actor,
        'director': director,
        'lines': lines.map((l) => l.toJson()).toList(),
      };

  factory MediaDetail.fromJson(Map<String, dynamic> j) => MediaDetail(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        pic: (j['pic'] ?? '').toString(),
        content: (j['content'] ?? '').toString(),
        remarks: (j['remarks'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        year: (j['year'] ?? '').toString(),
        area: (j['area'] ?? '').toString(),
        actor: (j['actor'] ?? '').toString(),
        director: (j['director'] ?? '').toString(),
        lines: ((j['lines'] as List?) ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => MediaPlayLine.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// 首页（分类 + 首屏列表）。
class MediaHome {
  MediaHome({required this.categories, required this.items, this.pageCount = 1});
  final List<MediaCategory> categories;
  final List<MediaItem> items;
  final int pageCount;
}

/// 观看历史条目。
class HistoryEntry {
  HistoryEntry({
    required this.id,
    required this.name,
    this.pic = '',
    this.category = '',
    this.episode = '',
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String pic;
  final String category;
  final String episode;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'pic': pic,
        'category': category,
        'episode': episode,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        pic: (j['pic'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        episode: (j['episode'] ?? '').toString(),
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
