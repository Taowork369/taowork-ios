import 'dart:convert';

import 'package:flutter/foundation.dart';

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
    this.scriptSiteCount = 0,
  });

  final List<MaccmsSite> sites;
  /// lives 里的直播订阅地址（m3u/txt/php 均支持，实际可用性由检测决定）。
  final List<String> liveUrls;
  /// 原始站点总数（含不支持的爬虫源），用于提示用户。
  final int siteCount;
  /// type=3/4 脚本爬虫源数量：iOS 无法执行 jar/js/python，必须明确提示跳过。
  final int scriptSiteCount;
}

/// 订阅解析：把用户导入的 tvbox 配置（JSON）拆成标准采集站点 + 直播源。
/// 只提取 type=0/1 的标准采集站，type=3/4 的脚本爬虫源跳过（iOS 无运行时）。
class Subscription {
  static const String _keySites = 'tv_maccms_sites';
  static const String _keyLiveUrls = 'tv_live_urls';
  static const String _keyChannels = 'tv_live_channels';
  static const String _keyName = 'tv_subscription_name';

  /// 订阅内容版本号。导入成功后 +1，点播/直播页监听它重新读取，
  /// 修复「在订阅页导入后切回点播仍显示未导入」的假死问题。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 解析配置文本：支持完整 tvbox 配置、站点数组、单个 maccms 接口。
  /// 真实配置常见 `//` 注释、行尾逗号甚至字符串里裸换行，先做容错清洗再 jsonDecode。
  static SubscriptionResult parse(String raw) {
    final String text = raw.trim().startsWith('\uFEFF') ? raw.trim().substring(1) : raw.trim();
    final dynamic decoded = jsonDecode(_cleanJson(text));

    final List<MaccmsSite> sites = <MaccmsSite>[];
    List<dynamic> rawSites = <dynamic>[];
    List<dynamic> lives = <dynamic>[];

    if (decoded is List) {
      rawSites = decoded;
    } else if (decoded is Map) {
      rawSites = decoded['sites'] is List ? decoded['sites'] as List : <dynamic>[];
      lives = decoded['lives'] is List ? decoded['lives'] as List : <dynamic>[];
    } else {
      throw const FormatException('配置不是 JSON 对象或数组');
    }

    int scriptSiteCount = 0;
    for (final dynamic e in rawSites) {
      if (e is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(e);
      final int type = _toInt(m['type']);
      if (type != 0 && type != 1) {
        scriptSiteCount++;
        continue;
      }
      final String api = (m['api'] ?? '').toString().trim();
      if (!api.toLowerCase().startsWith('http')) {
        scriptSiteCount++;
        continue;
      }
      sites.add(MaccmsSite.fromJson(m));
    }

    final List<String> liveUrls = <String>[];
    for (final dynamic e in lives) {
      if (e is! Map) continue;
      final String url = (e['url'] ?? '').toString().trim();
      // 不再只认 .m3u/.txt：不少配置用 .php/.nzk 动态输出 m3u，
      // 是否可用交给后面的真实请求检测决定。
      if (url.toLowerCase().startsWith('http')) liveUrls.add(url);
    }

    return SubscriptionResult(
      sites: sites,
      liveUrls: liveUrls,
      siteCount: rawSites.length,
      scriptSiteCount: scriptSiteCount,
    );
  }

  /// 清洗社区配置里常见的非标准 JSON 写法：
  /// 1. `//` 与 `/* */` 注释；2. 字符串内裸换行/控制字符；3. 行尾逗号。
  static String _cleanJson(String text) {
    final StringBuffer out = StringBuffer();
    String? quote;
    bool escaped = false;
    for (int i = 0; i < text.length; i++) {
      final String c = text[i];
      if (quote != null) {
        if (escaped) {
          out.write(c);
          escaped = false;
          continue;
        }
        if (c == '\\') {
          out.write(c);
          escaped = true;
          continue;
        }
        if (c == quote) quote = null;
        // 字符串里出现裸换行时 jsonDecode 会失败，直接丢弃该控制字符。
        if (c.codeUnitAt(0) < 32) continue;
        out.write(c);
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
        out.write(c);
        continue;
      }
      if (c == '/' && i + 1 < text.length && text[i + 1] == '/') {
        i += 2;
        while (i < text.length && text[i] != '\n' && text[i] != '\r') i++;
        if (i >= text.length) break;
        out.write(text[i]);
        continue;
      }
      if (c == '/' && i + 1 < text.length && text[i + 1] == '*') {
        i += 2;
        while (i + 1 < text.length && !(text[i] == '*' && text[i + 1] == '/')) {
          i++;
        }
        i += 1;
        continue;
      }
      out.write(c);
    }
    return out.toString().replaceAll(RegExp(r',(\s*[}\]])'), r'$1');
  }

  static int _toInt(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? -1;
    return -1;
  }

  /// 把单个 maccms 接口地址包装成可用站点（用户常把「接口」而不是配置文件粘进来）。
  static MaccmsSite? siteFromApiUrl(String input, {String? name}) {
    final String url = input.trim();
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !url.toLowerCase().startsWith('http')) {
      return null;
    }
    final String lower = url.toLowerCase();
    final int type =
        (lower.contains('/at/xml/') || lower.endsWith('.xml')) ? 0 : 1;
    return MaccmsSite(
      key: '${uri.host}${uri.path}',
      name: (name ?? '').trim().isEmpty ? uri.host : name!.trim(),
      api: url,
      type: type,
      searchable: true,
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
    // 存储格式是 [{"url": "..."}]，必须取 url 字段；早前直接 toString()
    // 会把整个 map 变成 "{url: ...}"，导致直播地址永远以 "{" 开头而拉不到。
    return Storage.getJsonList(_keyLiveUrls)
        .map((Map<String, dynamic> m) => (m['url'] ?? '').toString().trim())
        .where((String u) => u.isNotEmpty)
        .toList();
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
    Maccms.clearCache();
    // 通知所有 TV 子页刷新，避免 IndexedStack 里已构建的页面仍是旧状态。
    revision.value++;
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
