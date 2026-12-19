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

/// 内置主备源：用户给的配置文件地址，按主备顺序内置，管理中可一键检测添加。
/// 这些地址只是“配置入口”，真正加入的是配置里检测通过的标准采集站与直播源。
class RecommendedSource {
  const RecommendedSource({
    required this.name,
    required this.url,
    required this.note,
  });

  final String name;
  final String url;
  final String note;
}

const List<RecommendedSource> recommendedSources = <RecommendedSource>[
  RecommendedSource(
    name: '饭太硬官方',
    url: 'https://raw.githubusercontent.com/FongMi/TV/refs/heads/release/json/config.json',
    note: '首选 · 4K 资源丰富，更新快',
  ),
  RecommendedSource(
    name: '宝盒4K聚合',
    url: 'https://700sjro44343.vicp.fun/eggp/0415/tv.php',
    note: '主接口备用 · 自动跳转到最新地址',
  ),
  RecommendedSource(
    name: '摸鱼影视',
    url: 'https://tv.nxog.top/moyu.json',
    note: '线路多 · 纪录片与独播剧',
  ),
  RecommendedSource(
    name: '蓝色影视王二小',
    url: 'https://9280.kstore.vip/newwex.json',
    note: '点播补充 · 蓝色影视 4K/HD',
  ),
  RecommendedSource(
    name: '兔年影视仓4K',
    url: 'http://xhztv.top/4k.json',
    note: '4K 专用 · 含标准采集接口',
  ),
  RecommendedSource(
    name: '猫TV cattv',
    url: 'https://cdn.jsdelivr.net/gh/haha2313/cattv@main/conf.json',
    note: '学习源 · 200+ 标准采集站与直播分组',
  ),
];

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
