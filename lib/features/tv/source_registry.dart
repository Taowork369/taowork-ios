import '../../core/storage.dart';

/// 一条用户导入的订阅源（配置地址 / 单接口 / M3U / 粘贴的 JSON）。
/// 检测不通过的源不会被加入，也不会出现在娱乐页里。
class SubscriptionSource {
  SubscriptionSource({
    required this.id,
    required this.name,
    required this.input,
    required this.kind,
    required this.addedAt,
    this.lastOk = false,
    this.lastMessage = '',
    this.siteCount = 0,
    this.liveCount = 0,
    this.siteKeys = const <String>[],
    this.liveUrls = const <String>[],
  });

  final String id;
  final String name;
  final String input;
  final String kind;
  final String addedAt;
  final bool lastOk;
  final String lastMessage;
  final int siteCount;
  final int liveCount;
  final List<String> siteKeys;
  final List<String> liveUrls;

  SubscriptionSource copyWith({
    bool? lastOk,
    String? lastMessage,
    int? siteCount,
    int? liveCount,
    List<String>? siteKeys,
    List<String>? liveUrls,
  }) {
    return SubscriptionSource(
      id: id,
      name: name,
      input: input,
      kind: kind,
      addedAt: addedAt,
      lastOk: lastOk ?? this.lastOk,
      lastMessage: lastMessage ?? this.lastMessage,
      siteCount: siteCount ?? this.siteCount,
      liveCount: liveCount ?? this.liveCount,
      siteKeys: siteKeys ?? this.siteKeys,
      liveUrls: liveUrls ?? this.liveUrls,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'input': input,
        'kind': kind,
        'addedAt': addedAt,
        'lastOk': lastOk,
        'lastMessage': lastMessage,
        'siteCount': siteCount,
        'liveCount': liveCount,
        'siteKeys': siteKeys,
        'liveUrls': liveUrls,
      };

  factory SubscriptionSource.fromJson(Map<String, dynamic> j) {
    return SubscriptionSource(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '订阅源').toString(),
      input: (j['input'] ?? '').toString(),
      kind: (j['kind'] ?? 'config').toString(),
      addedAt: (j['addedAt'] ?? '').toString(),
      lastOk: j['lastOk'] == true,
      lastMessage: (j['lastMessage'] ?? '').toString(),
      siteCount: (j['siteCount'] is num) ? (j['siteCount'] as num).toInt() : 0,
      liveCount: (j['liveCount'] is num) ? (j['liveCount'] as num).toInt() : 0,
      siteKeys: (j['siteKeys'] is List)
          ? (j['siteKeys'] as List).map((Object? e) => e.toString()).toList()
          : <String>[],
      liveUrls: (j['liveUrls'] is List)
          ? (j['liveUrls'] as List).map((Object? e) => e.toString()).toList()
          : <String>[],
    );
  }
}

/// 订阅源注册表：支持多条源、删除、单条重测。
class SourceRegistry {
  static const String key = 'tv_source_registry';

  static List<SubscriptionSource> load() => Storage.getJsonList(key)
      .map((Map<String, dynamic> j) => SubscriptionSource.fromJson(j))
      .toList();

  static Future<bool> save(List<SubscriptionSource> list) =>
      Storage.setJsonList(
        key,
        list.map((SubscriptionSource s) => s.toJson()).toList(),
      );

  static Future<bool> upsert(SubscriptionSource source) async {
    final list = load();
    final idx = list.indexWhere((SubscriptionSource s) => s.id == source.id);
    if (idx >= 0) {
      list[idx] = source;
    } else {
      list.insert(0, source);
    }
    return save(list);
  }

  static Future<bool> remove(String id) =>
      save(load().where((SubscriptionSource s) => s.id != id).toList());
}
