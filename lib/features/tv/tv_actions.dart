import 'dart:async';

import 'package:flutter/foundation.dart';

import 'maccms.dart';
import 'playback_support.dart';
import 'source_registry.dart';
import 'subscription.dart';
import 'tv_source.dart';

class _ParsedInput {
  _ParsedInput({
    required this.sites,
    required this.liveUrls,
    required this.channels,
    required this.name,
    required this.kind,
    this.skippedCount = 0,
  });

  final List<MaccmsSite> sites;
  final List<String> liveUrls;
  final List<LiveChannel> channels;
  final String name;
  final String kind;
  final int skippedCount;
}

/// 娱乐页统一动作层：界面与小豆远程指令共用同一套逻辑。
/// 关键原则：任何源在加入前必须实际请求检测，失效源直接拒绝并给出原因。
class _CheckCache {
  const _CheckCache(this.result, this.at);

  final Map<String, dynamic> result;
  final DateTime at;
}

class TvActions {
  static final ValueNotifier<Map<String, dynamic>?> playRequest =
      ValueNotifier<Map<String, dynamic>?>(null);
  static final ValueNotifier<String?> sectionRequest =
      ValueNotifier<String?>(null);

  static const Duration _checkTimeout = Duration(seconds: 6);
  static const int _maxCheckSites = 10;
  static const int _maxCheckLive = 4;
  static const int _maxConcurrent = 5;
  static final Map<String, _CheckCache> _checkCache = <String, _CheckCache>{};

  /// 并发受限地跑检测：避免一次配置里几百个源同时发请求把网络打满。
  static Future<List<R>> _mapLimited<T, R>(
    List<T> items,
    Future<R> Function(T item) worker, {
    int concurrency = _maxConcurrent,
  }) async {
    if (items.isEmpty) return <R>[];
    final List<R> results = <R>[];
    int next = 0;
    Future<void> runner() async {
      while (true) {
        final int i = next++;
        if (i >= items.length) return;
        results.add(await worker(items[i]));
      }
    }

    final int lanes = concurrency.clamp(1, items.length);
    await Future.wait<List<void>>(
      List<int>.generate(lanes, (int i) => i).map((_) async {
        await runner();
        return <void>[];
      }),
    );
    return results;
  }

  /// 首页快速起播：最多试 8 个源，5 并发，首个成功立即返回。
  static Future<Map<String, dynamic>> loadHomeFast(
    List<MaccmsSite> sites, {
    int start = 0,
  }) async {
    if (sites.isEmpty) {
      return <String, dynamic>{'ok': false, 'message': '没有可用点播源'};
    }
    final List<MaccmsSite> candidates = <MaccmsSite>[];
    final Set<String> seen = <String>{};
    for (int k = 0; k < sites.length && candidates.length < 8; k++) {
      final MaccmsSite s = sites[(start + k) % sites.length];
      if (seen.add(s.api)) candidates.add(s);
    }
    final List<Map<String, dynamic>> results = await _mapLimited<MaccmsSite, Map<String, dynamic>>(
      candidates,
      (MaccmsSite site) async {
        final Stopwatch sw = Stopwatch()..start();
        try {
          final VodHome home = await Maccms.home(site).timeout(_checkTimeout);
          sw.stop();
          return <String, dynamic>{
            'ok': true,
            'site': site,
            'home': home,
            'ms': sw.elapsedMilliseconds,
          };
        } catch (e) {
          sw.stop();
          return <String, dynamic>{
            'ok': false,
            'site': site,
            'message': _short(e),
          };
        }
      },
    );
    Map<String, dynamic>? hit;
    for (final Map<String, dynamic> r in results) {
      if (r['ok'] == true) {
        hit = r;
        break;
      }
    }
    if (hit != null) {
      return <String, dynamic>{
        'ok': true,
        'site': hit['site'],
        'home': hit['home'],
        'ms': hit['ms'],
      };
    }
    return <String, dynamic>{
      'ok': false,
      'message': '前 ${candidates.length} 个源均不可用，请到订阅源重新检测',
    };
  }

  /// 清缓存：站点响应缓存、源检测缓存、订阅变更通知计数不重置。
  static void clearRuntimeCache() {
    _checkCache.clear();
    Maccms.clearCache();
  }

  static void navigate(String section) {
    final value = section.trim().toLowerCase();
    if (value == 'vod' || value == 'live') sectionRequest.value = value;
  }

  static String _short(Object error) {
    final text = error.toString().replaceAll(RegExp(r'\s+'), ' ');
    return text.length > 90 ? '${text.substring(0, 90)}…' : text;
  }

  /// raw.githubusercontent.com 在部分网络会被重置，按顺序尝试 CDN 镜像。
  /// 兼容 /owner/repo/refs/heads/branch/path 与 /owner/repo/branch/path 两种写法。
  static List<String> mirrorUrls(String input) {
    final Uri? uri = Uri.tryParse(input);
    if (uri == null || uri.host != 'raw.githubusercontent.com') {
      return <String>[input];
    }
    final List<String> parts =
        uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (parts.length < 4) return <String>[input];
    final String owner = parts[0];
    final String repo = parts[1];
    final bool isRefs = parts[2] == 'refs' && parts.length >= 5;
    final String ref = isRefs ? parts.sublist(3, 5).join('/') : parts[2];
    final String shortRef = isRefs ? parts[4] : parts[2];
    final String file = parts.sublist(isRefs ? 5 : 3).join('/');
    if (file.isEmpty) return <String>[input];
    return <String>[
      input,
      'https://cdn.jsdelivr.net/gh/$owner/$repo@$shortRef/$file',
      'https://fastly.jsdelivr.net/gh/$owner/$repo@$shortRef/$file',
      'https://github.com/$owner/$repo/raw/$ref/$file',
      'https://ghproxy.net/https://raw.githubusercontent.com/$owner/$repo/$ref/$file',
    ];
  }

  static Future<String> fetchText(String input) async {
    final List<String> errors = <String>[];
    for (final String url in mirrorUrls(input)) {
      try {
        return await Maccms.fetchText(url);
      } catch (e) {
        errors.add(_short(e));
      }
    }
    throw Exception('全部地址均失败：${errors.join('；')}');
  }

  static bool _looksLikeSingleApi(String text) {
    final String lower = text.toLowerCase();
    return lower.contains('api.php/provide/vod') ||
        lower.contains('/api/maccms') ||
        lower.contains('/api/provide/vod') ||
        lower.endsWith('.xml');
  }

  static Future<_ParsedInput> _parse(String input) async {
    final String text = input.trim();
    if (text.isEmpty) throw const FormatException('源地址不能为空');

    if (text.startsWith('{') || text.startsWith('[')) {
      final SubscriptionResult result = Subscription.parse(text);
      final List<LiveChannel> channels = <LiveChannel>[];
      return _ParsedInput(
        sites: result.sites,
        liveUrls: result.liveUrls,
        channels: channels,
        name: '粘贴的配置',
        kind: 'text',
        skippedCount: result.scriptSiteCount,
      );
    }

    final String lower = text.toLowerCase();
    if (lower.startsWith('#extm3u') || lower.startsWith('#extinf')) {
      final List<LiveChannel> channels = Subscription.parseM3uChannels(text);
      if (channels.isEmpty) throw const FormatException('M3U 中没有可播放频道');
      return _ParsedInput(
        sites: <MaccmsSite>[],
        liveUrls: <String>[],
        channels: channels,
        name: 'M3U 文本',
        kind: 'm3u',
      );
    }

    if (_looksLikeSingleApi(text)) {
      final MaccmsSite? site = Subscription.siteFromApiUrl(text);
      if (site == null) throw const FormatException('接口地址无效');
      return _ParsedInput(
        sites: <MaccmsSite>[site],
        liveUrls: <String>[],
        channels: <LiveChannel>[],
        name: site.name,
        kind: 'api',
      );
    }

    if (!lower.startsWith('http')) {
      throw const FormatException('请填写 http(s) 地址、配置 JSON 或 M3U 文本');
    }

    final String raw = await fetchText(text);
    final String body = raw.trim();
    if (body.startsWith('{') || body.startsWith('[')) {
      final SubscriptionResult result = Subscription.parse(body);
      return _ParsedInput(
        sites: result.sites,
        liveUrls: result.liveUrls,
        channels: <LiveChannel>[],
        name: text,
        kind: 'config',
        skippedCount: result.scriptSiteCount,
      );
    }
    final List<LiveChannel> channels = Subscription.parseM3uChannels(body);
    if (channels.isEmpty) {
      throw const FormatException('既不是 TVBox 配置，也不是 M3U 列表');
    }
    return _ParsedInput(
      sites: <MaccmsSite>[],
      liveUrls: <String>[],
      channels: channels,
      name: text,
      kind: 'm3u',
    );
  }

  static Future<Map<String, dynamic>> _checkSite(MaccmsSite site) async {
    final Stopwatch sw = Stopwatch()..start();
    try {
      final VodHome home =
          await Maccms.home(site).timeout(_checkTimeout);
      sw.stop();
      return <String, dynamic>{
        'ok': true,
        'name': site.name,
        'key': site.key,
        'message': '可用 · ${home.items.length} 条 · ${sw.elapsedMilliseconds}ms',
        'site': site,
      };
    } catch (e) {
      sw.stop();
      return <String, dynamic>{
        'ok': false,
        'name': site.name,
        'key': site.key,
        'message': _short(e),
      };
    }
  }

  static Future<Map<String, dynamic>> _checkLive(String url) async {
    final Stopwatch sw = Stopwatch()..start();
    try {
      final String raw = await Maccms.fetchText(url).timeout(_checkTimeout);
      final List<LiveChannel> channels =
          Subscription.parseM3uChannels(raw, fallbackName: '频道');
      sw.stop();
      return <String, dynamic>{
        'ok': true,
        'url': url,
        'channels': channels,
        'message': '可用 · ${channels.length} 个频道 · ${sw.elapsedMilliseconds}ms',
      };
    } catch (e) {
      sw.stop();
      return <String, dynamic>{
        'ok': false,
        'url': url,
        'message': _short(e),
      };
    }
  }

  /// 检测一个源：只做快速抽样，真实请求通过的站点/直播地址才会加入。
  /// 重试时传 force:true 跳过缓存；普通添加复用 5 分钟内结果。
  static Future<Map<String, dynamic>> check(
    String input, {
    bool force = false,
  }) async {
    final String key = input.trim();
    if (!force) {
      final _CheckCache? cached = _checkCache[key];
      if (cached != null &&
          DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
        return cached.result;
      }
    }
    try {
      final _ParsedInput parsed = await _parse(input);
      final Set<String> seenApi = <String>{};
      final List<MaccmsSite> candidates = <MaccmsSite>[];
      for (final MaccmsSite site in parsed.sites) {
        if (candidates.length >= _maxCheckSites) break;
        if (seenApi.add(site.api)) candidates.add(site);
      }
      final List<String> liveCandidates = parsed.liveUrls
          .toSet()
          .take(_maxCheckLive)
          .toList();

      final List<Map<String, dynamic>> siteResults =
          await _mapLimited<MaccmsSite, Map<String, dynamic>>(
        candidates,
        _checkSite,
      );
      final List<Map<String, dynamic>> liveResults =
          await _mapLimited<String, Map<String, dynamic>>(
        liveCandidates,
        _checkLive,
      );

      final List<MaccmsSite> sites = <MaccmsSite>[];
      final List<String> liveUrls = <String>[];
      final List<LiveChannel> channels = <LiveChannel>[];
      final List<String> failures = <String>[];
      for (final Map<String, dynamic> r in siteResults) {
        if (r['ok'] == true) {
          sites.add(r['site'] as MaccmsSite);
        } else {
          failures.add('${r['name']}：${r['message']}');
        }
      }
      for (final Map<String, dynamic> r in liveResults) {
        if (r['ok'] == true) {
          liveUrls.add(r['url'] as String);
          channels.addAll((r['channels'] as List<LiveChannel>));
        } else {
          failures.add('${r['url']}：${r['message']}');
        }
      }
      channels.addAll(parsed.channels);

      final bool ok =
          sites.isNotEmpty || liveUrls.isNotEmpty || channels.isNotEmpty;
      final String failureText =
          failures.isEmpty ? '' : '；跳过 ${failures.length} 个失效源';
      final String skippedText = parsed.skippedCount > 0
          ? '；已跳过 ${parsed.skippedCount} 个脚本源（iOS 不支持 jar/js）'
          : '';
      final String sampled = parsed.sites.length > candidates.length
          ? '（快速抽样 ${candidates.length}/${parsed.sites.length}）'
          : '';
      final String message = ok
          ? '检测通过$sampled：${sites.length} 个点播源 · ${liveUrls.length + (parsed.channels.isNotEmpty ? 1 : 0)} 个直播源'
              '$failureText$skippedText'
          : '检测失败$sampled：没有可用源'
              '${failures.isEmpty ? '' : '\n' + failures.take(5).join('\n')}'
              '$skippedText';

      final Map<String, dynamic> result = <String, dynamic>{
        'ok': ok,
        'message': message,
        'name': parsed.name,
        'kind': parsed.kind,
        'sites': sites,
        'liveUrls': liveUrls,
        'channels': channels,
        'failures': failures,
        'siteKeys': sites.map((MaccmsSite s) => s.key).toList(),
      };
      _checkCache[key] = _CheckCache(result, DateTime.now());
      return result;
    } catch (e) {
      return <String, dynamic>{
        'ok': false,
        'message': '检测失败：${_short(e)}',
        'sites': <MaccmsSite>[],
        'liveUrls': <String>[],
        'channels': <LiveChannel>[],
        'failures': <String>[_short(e)],
        'siteKeys': <String>[],
      };
    }
  }

  /// 检测通过后加入；同一 key / url 去重，避免重复导入产生重复条目。
  static Future<Map<String, dynamic>> add(String input) async {
    final Map<String, dynamic> result = await check(input);
    if (result['ok'] != true) {
      return <String, dynamic>{
        'ok': false,
        'message': result['message'],
        'data': <String, dynamic>{'failures': result['failures']},
      };
    }

    final List<MaccmsSite> sites = Subscription.loadSites();
    final Set<String> siteKeys = sites.map((MaccmsSite s) => s.key).toSet();
    for (final MaccmsSite s in (result['sites'] as List<MaccmsSite>)) {
      if (siteKeys.add(s.key)) sites.add(s);
    }

    final List<String> liveUrls = Subscription.loadLiveUrls();
    final Set<String> urls = liveUrls.toSet();
    for (final String u in (result['liveUrls'] as List<String>)) {
      if (urls.add(u)) liveUrls.add(u);
    }

    final List<LiveChannel> channels = Subscription.loadChannels();
    final Set<String> channelUrls = channels.map((LiveChannel c) => c.url).toSet();
    for (final LiveChannel c in (result['channels'] as List<LiveChannel>)) {
      if (channelUrls.add(c.url)) channels.add(c);
    }

    await Subscription.saveSites(sites);
    await Subscription.saveLiveUrls(liveUrls);
    await Subscription.saveChannels(channels);

    final SubscriptionSource source = SubscriptionSource(
      id: 'src_${DateTime.now().microsecondsSinceEpoch}',
      name: (result['name'] as String).isEmpty
          ? '订阅源 ${DateTime.now().month}/${DateTime.now().day}'
          : result['name'] as String,
      input: input.trim(),
      kind: result['kind'] as String,
      addedAt: DateTime.now().toIso8601String(),
      lastOk: true,
      lastMessage: result['message'] as String,
      siteCount: (result['sites'] as List<MaccmsSite>).length,
      liveCount: (result['liveUrls'] as List<String>).length +
          (result['channels'] as List<LiveChannel>).length,
      siteKeys: result['siteKeys'] as List<String>,
      liveUrls: <String>[
        ...(result['liveUrls'] as List<String>),
        ...(result['channels'] as List<LiveChannel>).map((LiveChannel c) => c.url),
      ],
    );
    await SourceRegistry.upsert(source);
    Subscription.revision.value++;
    return <String, dynamic>{
      'ok': true,
      'message': result['message'] as String,
      'data': <String, dynamic>{
        'source': source.toJson(),
        'sites': sites.length,
        'liveChannels': channels.length,
      },
    };
  }

  /// 多条地址一次添加：逐条检测，返回的 results 里逐条给出成功/失败原因。
  static Future<Map<String, dynamic>> addMany(List<String> inputs) async {
    final List<String> lines = inputs
        .expand((String s) => s.split(RegExp(r'\r?\n')))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
    final List<Map<String, dynamic>> results = <Map<String, dynamic>>[];
    for (final String line in lines) {
      final Map<String, dynamic> r = await add(line);
      results.add(<String, dynamic>{
        'input': line,
        'ok': r['ok'] == true,
        'message': r['message'],
      });
    }
    final int okCount = results.where((Map<String, dynamic> r) => r['ok'] == true).length;
    return <String, dynamic>{
      'ok': okCount > 0,
      'message': '已添加 $okCount/${lines.length} 条可用源',
      'data': <String, dynamic>{
        'total': lines.length,
        'added': okCount,
        'results': results,
        'sites': Subscription.loadSites().length,
        'liveChannels': Subscription.loadChannels().length,
      },
    };
  }

  /// 按「剩余仍可用订阅源」重建有效站点，避免多个源共用同一站点时误删。
  static Future<Map<String, dynamic>> _rebuildFromSources(
    List<SubscriptionSource> sources,
  ) async {
    final Set<String> keys = <String>{};
    final Set<String> urls = <String>{};
    for (final SubscriptionSource s in sources) {
      if (!s.lastOk) continue;
      keys.addAll(s.siteKeys);
      urls.addAll(s.liveUrls);
    }
    final List<MaccmsSite> sites = Subscription.loadSites()
        .where((MaccmsSite s) => keys.contains(s.key))
        .toList();
    final List<String> liveUrls = Subscription.loadLiveUrls()
        .where((String u) => urls.contains(u))
        .toList();
    final List<LiveChannel> channels = Subscription.loadChannels()
        .where((LiveChannel c) => urls.contains(c.url))
        .toList();
    await Subscription.saveSites(sites);
    await Subscription.saveLiveUrls(liveUrls);
    await Subscription.saveChannels(channels);
    await SourceRegistry.save(sources);
    Maccms.clearCache();
    Subscription.revision.value++;
    return <String, dynamic>{
      'sites': sites.length,
      'liveChannels': channels.length,
    };
  }

  static Future<Map<String, dynamic>> delete(String id) async {
    final List<SubscriptionSource> all = SourceRegistry.load();
    final int idx = all.indexWhere((SubscriptionSource s) => s.id == id);
    if (idx < 0) {
      return <String, dynamic>{'ok': false, 'message': '未找到该订阅源'};
    }
    final String name = all[idx].name;
    all.removeAt(idx);
    final Map<String, dynamic> counts = await _rebuildFromSources(all);
    return <String, dynamic>{
      'ok': true,
      'message': '已删除订阅源：$name',
      'data': counts,
    };
  }

  static Future<Map<String, dynamic>> deleteMany(List<String> ids) async {
    final Set<String> target = ids.toSet();
    final List<SubscriptionSource> all = SourceRegistry.load();
    final int before = all.length;
    all.removeWhere((SubscriptionSource s) => target.contains(s.id));
    final int removed = before - all.length;
    if (removed == 0) {
      return <String, dynamic>{'ok': false, 'message': '没有选中任何订阅源'};
    }
    final Map<String, dynamic> counts = await _rebuildFromSources(all);
    return <String, dynamic>{
      'ok': true,
      'message': '已删除 $removed 条订阅源',
      'data': counts,
    };
  }

  static Future<Map<String, dynamic>> clearAll() async {
    await SourceRegistry.save(<SubscriptionSource>[]);
    await Subscription.saveSites(<MaccmsSite>[]);
    await Subscription.saveLiveUrls(<String>[]);
    await Subscription.saveChannels(<LiveChannel>[]);
    await Subscription.setName('');
    Maccms.clearCache();
    Subscription.revision.value++;
    return <String, dynamic>{
      'ok': true,
      'message': '已清空全部订阅源',
      'data': <String, dynamic>{'sites': 0, 'liveChannels': 0},
    };
  }

  static Future<Map<String, dynamic>> deleteInvalid() async {
    final List<SubscriptionSource> all = SourceRegistry.load();
    final List<SubscriptionSource> kept =
        all.where((SubscriptionSource s) => s.lastOk).toList();
    final int removed = all.length - kept.length;
    if (removed == 0) {
      return <String, dynamic>{'ok': false, 'message': '没有失效源'};
    }
    final Map<String, dynamic> counts = await _rebuildFromSources(kept);
    return <String, dynamic>{
      'ok': true,
      'message': '已清理 $removed 条失效源',
      'data': counts,
    };
  }

  /// 重新检测：跳过缓存，按最新结果重建该源贡献的站点/直播。
  static Future<Map<String, dynamic>> retest(String id) async {
    final List<SubscriptionSource> all = SourceRegistry.load();
    final int idx = all.indexWhere((SubscriptionSource s) => s.id == id);
    if (idx < 0) {
      return <String, dynamic>{'ok': false, 'message': '未找到该订阅源'};
    }
    final SubscriptionSource old = all[idx];
    final Map<String, dynamic> checked =
        await check(old.input, force: true);
    final bool ok = checked['ok'] == true;
    final List<String> finalKeys = ok
        ? (checked['siteKeys'] as List<String>)
        : <String>[];
    final List<String> finalUrls = ok
        ? <String>[
            ...(checked['liveUrls'] as List<String>),
            ...(checked['channels'] as List<LiveChannel>)
                .map((LiveChannel c) => c.url),
          ]
        : <String>[];
    all[idx] = old.copyWith(
      lastOk: ok,
      lastMessage: checked['message'] as String,
      siteCount: finalKeys.length,
      liveCount: finalUrls.length,
      siteKeys: finalKeys,
      liveUrls: finalUrls,
    );
    final Map<String, dynamic> counts = await _rebuildFromSources(all);
    return <String, dynamic>{
      'ok': ok,
      'message': checked['message'] as String,
      'data': <String, dynamic>{
        ...counts,
        'failures': checked['failures'],
      },
    };
  }

  /// 聚合搜索：并发受限、边搜边出结果，单站失败不影响其他源。
  static Future<Map<String, dynamic>> search(
    String keyword, {
    void Function(int count, int total)? onProgress,
  }) async {
    final String kw = keyword.trim();
    if (kw.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': '搜索词不能为空',
        'data': <String, dynamic>{'hits': <Map<String, dynamic>>[]},
      };
    }
    final Set<String> seen = <String>{};
    final List<MaccmsSite> sites = Subscription.loadSites()
        .where((MaccmsSite s) => s.searchable && seen.add(s.api))
        .take(12)
        .toList();
    final List<Map<String, dynamic>> hits = <Map<String, dynamic>>[];
    final List<String> errors = <String>[];
    await _mapLimited<MaccmsSite, void>(
      sites,
      (MaccmsSite site) async {
        try {
          final List<VodItem> rows =
              await Maccms.search(site, kw).timeout(_checkTimeout);
          for (final VodItem item in rows.take(30)) {
            hits.add(<String, dynamic>{
              'siteKey': site.key,
              'siteName': site.name,
              'id': item.id,
              'name': item.name,
              'pic': item.pic,
              'remarks': item.remarks,
              'category': item.category,
              'year': item.year,
              'area': item.area,
              'tag': item.tag,
            });
          }
          onProgress?.call(hits.length, sites.length);
        } catch (e) {
          errors.add('${site.name}：${_short(e)}');
          onProgress?.call(hits.length, sites.length);
        }
      },
    );
    return <String, dynamic>{
      'ok': hits.isNotEmpty,
      'message': hits.isEmpty
          ? '没有找到结果${errors.isEmpty ? '' : '；${errors.length} 个源不可用'}'
          : '找到 ${hits.length} 条结果${errors.isEmpty ? '' : '；${errors.length} 个源不可用'}',
      'data': <String, dynamic>{
        'hits': hits,
        'errors': errors,
        'keyword': kw,
        'searched': sites.length,
      },
    };
  }

  static Future<Map<String, dynamic>> playVod(
    String siteKey,
    String id, {
    String episode = '',
  }) async {
    final MaccmsSite? site = Subscription.loadSites()
        .where((MaccmsSite s) => s.key == siteKey)
        .isEmpty
        ? null
        : Subscription.loadSites().firstWhere((MaccmsSite s) => s.key == siteKey);
    if (site == null) {
      return <String, dynamic>{'ok': false, 'message': '未找到该点播源'};
    }
    try {
      final VodDetail detail = await Maccms.detail(site, id).timeout(_checkTimeout);
      if (detail.lines.isEmpty || detail.lines.first.episodes.isEmpty) {
        return <String, dynamic>{'ok': false, 'message': '该影片没有可播放线路'};
      }
      final List<VodPlayLine> lines = detail.lines
          .map((VodPlayLine line) => VodPlayLine(
                name: line.name,
                episodes: line.episodes
                    .where((VodEpisode ep) => _episodeSupported(ep.url))
                    .toList(),
              ))
          .where((VodPlayLine line) => line.episodes.isNotEmpty)
          .toList();
      if (lines.isEmpty) {
        return <String, dynamic>{
          'ok': false,
          'message': '该影片线路均为当前 iPhone 不支持的格式'
        };
      }
      final int lineIndex = episode.isEmpty
          ? 0
          : lines.indexWhere((VodPlayLine line) => line.episodes.any(
                (VodEpisode ep) => _episodeNameMatches(ep.name, episode),
              ));
      final int safeLine = lineIndex < 0 ? 0 : lineIndex;
      final List<VodEpisode> episodes = lines[safeLine].episodes;
      final int epIndex = episode.isEmpty
          ? 0
          : episodes.indexWhere(
              (VodEpisode ep) => _episodeNameMatches(ep.name, episode));
      final int safeEp = epIndex < 0 ? 0 : epIndex;
      final VodEpisode ep = episodes[safeEp];
      final List<TvSource> alternates = <TvSource>[];
      for (final VodPlayLine line in lines) {
        for (final VodEpisode alt in line.episodes) {
          if (alt.url == ep.url) continue;
          if (alternates.length >= 8) break;
          alternates.add(TvSource(
            id: '${site.key}_${id}_${alt.name}',
            name: '${detail.name} · ${alt.name}',
            url: alt.url,
            kind: 'network',
            group: line.name,
          ));
        }
      }
      playRequest.value = <String, dynamic>{
        'source': TvSource(
          id: '${site.key}_${id}_${ep.name}',
          name: '${detail.name} · ${ep.name}',
          url: ep.url,
          kind: 'network',
          group: lines[safeLine].name,
        ),
        'alternates': alternates,
        'at': DateTime.now().microsecondsSinceEpoch,
      };
      return <String, dynamic>{
        'ok': true,
        'message': '已开始播放 ${detail.name} ${ep.name}',
        'data': <String, dynamic>{
          'episode': ep.name,
          'line': lines[safeLine].name,
          'alternates': alternates.length,
        },
      };
    } catch (e) {
      return <String, dynamic>{'ok': false, 'message': '播放失败：${_short(e)}'};
    }
  }

  static bool _episodeSupported(String url) => PlaybackSupport.supports(url);

  static bool _episodeNameMatches(String name, String query) {
    final String n = name.toLowerCase().replaceAll(RegExp(r'\s'), '');
    final String q = query.toLowerCase().replaceAll(RegExp(r'\s'), '');
    if (n == q || n.contains(q)) return true;
    final String digits = query.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return false;
    return n.contains(digits) || n.contains(digits.padLeft(2, '0'));
  }

  static Map<String, dynamic> playLive(String url) {
    final List<LiveChannel> channels = Subscription.loadChannels();
    LiveChannel? matched;
    for (final LiveChannel c in channels) {
      if (c.url == url || c.name == url) {
        matched = c;
        break;
      }
    }
    final String finalUrl = matched?.url ?? url.trim();
    if (!finalUrl.toLowerCase().startsWith('http')) {
      return <String, dynamic>{'ok': false, 'message': '直播地址无效'};
    }
    playRequest.value = <String, dynamic>{
      'source': TvSource(
        id: 'live_${finalUrl.hashCode}',
        name: matched?.name ?? '直播',
        url: finalUrl,
        kind: 'network',
        group: matched?.group ?? '直播',
      ),
      'at': DateTime.now().microsecondsSinceEpoch,
    };
    return <String, dynamic>{'ok': true, 'message': '已开始播放直播'};
  }

  static Future<Map<String, dynamic>> refreshLive() async {
    final List<String> urls = Subscription.loadLiveUrls();
    if (urls.isEmpty) {
      return <String, dynamic>{'ok': false, 'message': '还没有直播源'};
    }
    final List<Map<String, dynamic>> results =
        await Future.wait(urls.map(_checkLive));
    final List<LiveChannel> merged = <LiveChannel>[];
    final Set<String> seen = <String>{};
    final List<String> errors = <String>[];
    for (final Map<String, dynamic> r in results) {
      if (r['ok'] == true) {
        for (final LiveChannel c in (r['channels'] as List<LiveChannel>)) {
          if (seen.add(c.url)) merged.add(c);
        }
      } else {
        errors.add(r['message'] as String);
      }
    }
    if (merged.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': '直播频道刷新失败：${errors.take(2).join('；')}',
      };
    }
    await Subscription.saveChannels(merged);
    Subscription.revision.value++;
    return <String, dynamic>{
      'ok': true,
      'message': '已刷新 ${merged.length} 个频道',
      'data': <String, dynamic>{'channels': merged.length},
    };
  }

  static Map<String, dynamic> snapshot() {
    final List<SubscriptionSource> sources = SourceRegistry.load();
    return <String, dynamic>{
      'sources': sources.map((SubscriptionSource s) => s.toJson()).toList(),
      'sites': Subscription.loadSites()
          .map((MaccmsSite s) => <String, dynamic>{
                'key': s.key,
                'name': s.name,
                'api': s.api,
                'type': s.type,
              })
          .toList(),
      'liveUrls': Subscription.loadLiveUrls(),
      'liveChannels': Subscription.loadChannels().length,
    };
  }
}
