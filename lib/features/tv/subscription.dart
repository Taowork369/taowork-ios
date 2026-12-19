import 'dart:convert';

import '../../core/storage.dart';
import 'maccms.dart';

/// 直播频道（来自订阅 lives 里的 m3u）。
class LiveChannel {
  LiveChannel({required this.name, required this.url, this.group = '直播'});
  final String name;
  final String url;
  final String group;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'url': url,
        'group': group,
      };

  factory LiveChannel.fromJson(Map<String, dynamic> j) => LiveChannel(
        name: (j['name'] ?? '未命名').toString(),
        url: (j['url'] ?? '').toString(),
        group: (j['group'] ?? '直播').toString(),
      );
}

/// 订阅解析结果。
class SubscriptionResult {
  SubscriptionResult({
    required this.sites,
    required this.liveUrls,
    required this.siteCount,
  });

  final List<MaccmsSite> sites;
  /// lives 里的 m3u 订阅地址（供后续下载解析频道）。
  final List<String> liveUrls;
  /// 原始站点总数（含不支持的爬虫源），用于提示用户。
  final int siteCount;
}

/// 订阅解析：把用户导入的 tvbox 配置（JSON）拆成标准采集站点 + 直播源。
/// 只提取 type=0/1 的标准采集站，type=3/4 的脚本爬虫源跳过（iOS 无运行时）。
class Subscription {
  static const String _keySites = 'tv_maccms_sites';
  static const String _keyLiveUrls = 'tv_live_urls';
  static const String _keyChannels = 'tv_live_channels';
  static const String _keyName = 'tv_subscription_name';

  /// 解析配置 JSON 文本。
  static SubscriptionResult parse(String raw) {
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! Map) throw const FormatException('配置不是 JSON 对象');

    final List<MaccmsSite> sites = <MaccmsSite>[];
    final List<dynamic> rawSites = decoded['sites'] is List ? decoded['sites'] as List : <dynamic>[];
    for (final dynamic e in rawSites) {
      if (e is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(e);
      final int type = (m['type'] is num) ? (m['type'] as num).toInt() : -1;
      if (type != 0 && type != 1) continue;
      final String api = (m['api'] ?? '').toString().trim();
      if (!api.startsWith('http')) continue;
      sites.add(MaccmsSite.fromJson(m));
    }

    final List<String> liveUrls = <String>[];
    final List<dynamic> lives = decoded['lives'] is List ? decoded['lives'] as List : <dynamic>[];
    for (final dynamic e in lives) {
      if (e is! Map) continue;
      final String url = (e['url'] ?? '').toString().trim();
      if (url.startsWith('http') && (url.contains('.m3u') || url.contains('.txt'))) {
        liveUrls.add(url);
      }
    }

    return SubscriptionResult(
      sites: sites,
      liveUrls: liveUrls,
      siteCount: rawSites.length,
    );
  }

  // ---------- 站点持久化 ----------

  static List<MaccmsSite> loadSites() {
    return Storage.getJsonList(_keySites)
        .map((Map<String, dynamic> j) => MaccmsSite.fromJson(j))
        .toList();
  }

  static Future<void> saveSites(List<MaccmsSite> sites) async {
    await Storage.setJsonList(
      _keySites,
      sites.map((MaccmsSite s) => s.toJson()).toList(),
    );
  }

  // ---------- 直播源地址持久化 ----------

  static List<String> loadLiveUrls() {
    final List<dynamic> raw = Storage.getJsonList(_keyLiveUrls);
    return raw.map((dynamic e) => e.toString()).toList();
  }

  static Future<void> saveLiveUrls(List<String> urls) async {
    await Storage.setJsonList(
      _keyLiveUrls,
      urls.map((String u) => <String, dynamic>{'url': u}).toList(),
    );
  }

  // ---------- 直播频道持久化 ----------

  static List<LiveChannel> loadChannels() {
    return Storage.getJsonList(_keyChannels)
        .map((Map<String, dynamic> j) => LiveChannel.fromJson(j))
        .toList();
  }

  static Future<void> saveChannels(List<LiveChannel> channels) async {
    await Storage.setJsonList(
      _keyChannels,
      channels.map((LiveChannel c) => c.toJson()).toList(),
    );
  }

  // ---------- 订阅名称 ----------

  static String getName() => Storage.getString(_keyName) ?? '';

  static Future<void> setName(String name) async {
    await Storage.setString(_keyName, name);
  }

  /// 一次性写入订阅解析结果。
  static Future<void> apply(
    SubscriptionResult result, {
    String name = '',
    List<LiveChannel>? channels,
  }) async {
    await saveSites(result.sites);
    await saveLiveUrls(result.liveUrls);
    if (channels != null) await saveChannels(channels);
    if (name.isNotEmpty) await setName(name);
  }

  /// 从 M3U 文本解析直播频道（复用通用规则，命名按 #EXTINF + group-title）。
  static List<LiveChannel> parseM3uChannels(String text, {String fallbackName = '频道'}) {
    final List<LiveChannel> out = <LiveChannel>[];
    String pendingName = '';
    String group = '直播';
    final List<String> lines = text
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\r?\n'));
    int idx = 0;
    for (final String raw in lines) {
      final String line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final int comma = line.indexOf(',');
        String n = comma >= 0 ? line.substring(comma + 1).trim() : '';
        final RegExp grp = RegExp(r'group-title="([^"]*)"');
        final RegExpMatch? gm = grp.firstMatch(line);
        if (gm != null && gm.group(1) != null && gm.group(1)!.isNotEmpty) {
          group = gm.group(1)!;
        }
        pendingName = n;
      } else if (line.startsWith('#')) {
        continue;
      } else {
        final bool plausible = line.startsWith('http') &&
            (line.contains('.m3u8') || line.contains('.mp4') || line.contains('://'));
        if (!plausible) continue;
        idx += 1;
        out.add(LiveChannel(
          name: pendingName.isEmpty ? '$fallbackName $idx' : pendingName,
          url: line,
          group: group,
        ));
        pendingName = '';
      }
    }
    return out;
  }
}
