import 'dart:async';

import 'package:flutter/foundation.dart';

import 'maccms.dart';
import 'playback_support.dart';
import 'subscription.dart';
import 'tv_actions.dart';
import 'tv_library.dart';
import 'tv_source.dart';

/// 小豆远程动作层。
/// 原则：界面能手动做的（搜索、筛选、收藏、找片源、选集、横屏）小豆都能调用，
/// 且共用同一套数据逻辑，避免远程与本地行为不一致。
class TvRemote {
  /// UI 侧跟随远程指令的轻通知：站点切换、筛选、详情页、历史/收藏入口。
  static final ValueNotifier<Map<String, dynamic>?> uiRequest =
      ValueNotifier<Map<String, dynamic>?>(null);

  static String _norm(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\u3000]+'), '')
      .replaceAll(RegExp(r'[《》「」【】\[\]()（）·—\-_:,，。.!！?？]'), '');

  /// 精准：归一化后完全相等，或影片名是关键词的完整包含且长度差不超过 2。
  /// 模糊：包含关键词，或关键词的每个字符按顺序出现。
  static bool _matches(String name, String keyword, String mode) {
    final String n = _norm(name);
    final String k = _norm(keyword);
    if (n.isEmpty || k.isEmpty) return false;
    if (mode == 'exact') return n == k || (n.contains(k) && n.length - k.length <= 2);
    if (n.contains(k)) return true;
    int cursor = 0;
    for (final String ch in k.split('')) {
      final int idx = n.indexOf(ch, cursor);
      if (idx < 0) return false;
      cursor = idx + 1;
    }
    return true;
  }

  static Future<List<R>> _limited<T, R>(
    List<T> items,
    Future<R> Function(T item) worker, {
    int concurrency = 5,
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
    await Future.wait<void>(
      List<int>.generate(lanes, (int i) => i).map((_) => runner()),
    );
    return results;
  }

  static String _short(Object error) {
    final String text = error.toString().replaceAll(RegExp(r'\s+'), ' ');
    return text.length > 90 ? '${text.substring(0, 90)}…' : text;
  }

  /// 影片搜索：mode=exact 精准 / fuzzy 模糊；siteKey 可限定单个站点。
  static Future<Map<String, dynamic>> search(
    String keyword, {
    String mode = 'fuzzy',
    String siteKey = '',
    int limit = 60,
  }) async {
    final String kw = keyword.trim();
    if (kw.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': '搜索词不能为空',
        'data': <String, dynamic>{'hits': <Map<String, dynamic>>[]},
      };
    }
    final String safeMode = mode == 'exact' ? 'exact' : 'fuzzy';
    final List<Map<String, dynamic>> local = <Map<String, dynamic>>[];
    for (final TvLibraryItem item in <List<TvLibraryItem>>[
      TvLibrary.loadHistory(limit: 40),
      TvLibrary.loadFavorites(),
    ].expand((List<TvLibraryItem> list) => list)) {
      if (_matches(item.name, kw, safeMode)) {
        local.add(<String, dynamic>{
          'siteKey': item.siteKey,
          'siteName': item.siteName,
          'id': item.vid,
          'name': item.name,
          'pic': item.pic,
          'category': item.category,
          'year': item.year,
          'area': item.area,
          'tag': item.tag,
          'source': 'local',
        });
      }
    }
    final Set<String> seenLocal = <String>{};
    local.removeWhere((Map<String, dynamic> h) =>
        !seenLocal.add('${h['siteKey']}_${h['id']}'));

    final Map<String, dynamic> remote = await TvActions.search(kw);
    final List<Map<String, dynamic>> hits = <Map<String, dynamic>>[];
    for (final dynamic raw in (remote['data']?['hits'] as List? ?? const <dynamic>[])) {
      final Map<String, dynamic> hit = Map<String, dynamic>.from(raw as Map);
      if (siteKey.isNotEmpty && hit['siteKey'].toString() != siteKey) continue;
      if (!_matches(hit['name'].toString(), kw, safeMode)) continue;
      hit['source'] = 'site';
      hits.add(hit);
    }
    for (final Map<String, dynamic> hit in local) {
      if (siteKey.isEmpty || hit['siteKey'].toString() == siteKey) hits.add(hit);
    }
    // 精准优先：完全同名排前；其余按原名长度（越短越接近）。
    hits.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
      final bool ae = _norm(a['name'].toString()) == _norm(kw);
      final bool be = _norm(b['name'].toString()) == _norm(kw);
      if (ae != be) return ae ? -1 : 1;
      return a['name'].toString().length.compareTo(b['name'].toString().length);
    });
    final List<Map<String, dynamic>> trimmed =
        hits.take(limit.clamp(1, 200)).toList();
    return <String, dynamic>{
      'ok': trimmed.isNotEmpty,
      'message': trimmed.isEmpty
          ? '没有找到影片（${safeMode == 'exact' ? '精准' : '模糊'}搜索）'
          : '找到 ${trimmed.length} 部影片（${safeMode == 'exact' ? '精准' : '模糊'}）',
      'data': <String, dynamic>{
        'hits': trimmed,
        'mode': safeMode,
        'keyword': kw,
        'count': trimmed.length,
      },
    };
  }

  /// 寻找片源：按片名（可带 id/siteKey）跨站点找详情，返回全部线路与集数，
  /// 并标记当前 iPhone 是否支持播放该格式。
  static Future<Map<String, dynamic>> findSources({
    required String name,
    String id = '',
    String siteKey = '',
    int limit = 8,
  }) async {
    final String kw = name.trim();
    if (kw.isEmpty && id.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': 'name 或 id 必填',
        'data': <String, dynamic>{'sources': <Map<String, dynamic>>[]},
      };
    }
    final List<MaccmsSite> all = Subscription.loadSites();
    final List<MaccmsSite> sites = <MaccmsSite>[];
    final Set<String> seen = <String>{};
    if (siteKey.isNotEmpty) {
      for (final MaccmsSite s in all) {
        if (s.key == siteKey && seen.add(s.api)) sites.add(s);
      }
    } else {
      for (final MaccmsSite s in all) {
        if (sites.length >= limit.clamp(1, 20)) break;
        if (seen.add(s.api)) sites.add(s);
      }
    }
    if (sites.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': '没有可用点播源，请先到「我的 → 订阅源」导入',
        'data': <String, dynamic>{'sources': <Map<String, dynamic>>[]},
      };
    }

    final List<Map<String, dynamic>> results =
        await _limited<MaccmsSite, Map<String, dynamic>>(
      sites,
      (MaccmsSite site) async {
        try {
          String vodId = id.trim();
          String vodName = kw;
          if (vodId.isEmpty) {
            final List<VodItem> rows =
                await Maccms.search(site, kw).timeout(const Duration(seconds: 8));
            VodItem? best;
            for (final VodItem item in rows) {
              if (_norm(item.name) == _norm(kw)) {
                best = item;
                break;
              }
            }
            final List<VodItem> fuzzy =
                rows.where((VodItem i) => _matches(i.name, kw, 'fuzzy')).toList();
            best ??= fuzzy.isEmpty ? null : fuzzy.first;
            if (best == null) {
              return <String, dynamic>{'ok': false, 'site': site};
            }
            vodId = best.id;
            vodName = best.name;
          }
          final VodDetail detail =
              await Maccms.detail(site, vodId).timeout(const Duration(seconds: 8));
          final List<Map<String, dynamic>> lines = <Map<String, dynamic>>[];
          int supported = 0;
          int blocked = 0;
          for (final VodPlayLine line in detail.lines) {
            final List<Map<String, dynamic>> episodes = <Map<String, dynamic>>[];
            for (final VodEpisode ep in line.episodes) {
              final bool ok = PlaybackSupport.supports(ep.url);
              if (ok) {
                supported++;
              } else {
                blocked++;
              }
              episodes.add(<String, dynamic>{
                'name': ep.name,
                'url': ep.url,
                'supported': ok,
                'reason': ok ? '' : PlaybackSupport.reason(ep.url),
              });
            }
            lines.add(<String, dynamic>{
              'name': line.name,
              'episodes': episodes,
            });
          }
          return <String, dynamic>{
            'ok': lines.isNotEmpty,
            'site': site,
            'id': vodId,
            'name': vodName.isEmpty ? detail.name : vodName,
            'pic': detail.pic,
            'category': detail.category,
            'year': detail.year,
            'area': detail.area,
            'tag': detail.tag,
            'lines': lines,
            'supported': supported,
            'blocked': blocked,
          };
        } catch (e) {
          return <String, dynamic>{'ok': false, 'site': site, 'error': _short(e)};
        }
      },
    );

    final List<Map<String, dynamic>> sources = <Map<String, dynamic>>[];
    for (final Map<String, dynamic> r in results) {
      if (r['ok'] != true) continue;
      final MaccmsSite site = r['site'] as MaccmsSite;
      sources.add(<String, dynamic>{
        'siteKey': site.key,
        'siteName': site.name,
        'id': r['id'],
        'name': r['name'],
        'pic': r['pic'],
        'category': r['category'],
        'year': r['year'],
        'area': r['area'],
        'tag': r['tag'],
        'lines': r['lines'],
        'supported': r['supported'],
        'blocked': r['blocked'],
      });
    }
    return <String, dynamic>{
      'ok': sources.isNotEmpty,
      'message': sources.isEmpty
          ? '没有找到可用片源'
          : '找到 ${sources.length} 个片源，共 ${sources.fold<int>(0, (int s, Map<String, dynamic> x) => s + (x['supported'] as int))} 集可播放',
      'data': <String, dynamic>{
        'sources': sources,
        'count': sources.length,
      },
    };
  }

  static int? _episodeNumber(String text) {
    final String digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return int.tryParse(digits);
  }

  static bool _episodeMatches(String episodeName, String query) {
    final String n = _norm(episodeName);
    final String q = _norm(query);
    if (n.isEmpty || q.isEmpty) return false;
    if (n == q) return true;
    final int? num = _episodeNumber(query);
    if (num != null) {
      final String digits = num.toString();
      if (n == digits || n == digits.padLeft(2, '0')) return true;
      // 「第03集」包含 03；「第3集」包含 3。避免 3 误命中 13。
      final RegExp re = RegExp(r'(?:^|[^0-9])0*' + digits + r'(?:$|[^0-9])');
      if (re.hasMatch(n)) return true;
    }
    return n.contains(q);
  }

  /// 精准查找某影片第几集：可传 episode="第3集" / "03" / "EP03"。
  /// autoPlay=true 时直接通过同一套 playRequest 打开播放器。
  static Future<Map<String, dynamic>> findEpisode({
    required String name,
    required String episode,
    String id = '',
    String siteKey = '',
    bool autoPlay = false,
  }) async {
    final String ep = episode.trim();
    if (ep.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'message': 'episode 必填，例如「第3集」或「03」',
        'data': <String, dynamic>{},
      };
    }
    final Map<String, dynamic> found = await findSources(
      name: name,
      id: id,
      siteKey: siteKey,
      limit: siteKey.isEmpty ? 8 : 1,
    );
    if (found['ok'] != true) return found;
    final List<Map<String, dynamic>> sources =
        (found['data'] as Map)['sources'] as List<Map<String, dynamic>>;
    final int? number = _episodeNumber(ep);
    for (final Map<String, dynamic> source in sources) {
      final List<Map<String, dynamic>> lines =
          (source['lines'] as List).cast<Map<String, dynamic>>();
      for (final Map<String, dynamic> line in lines) {
        final List<Map<String, dynamic>> episodes =
            (line['episodes'] as List).cast<Map<String, dynamic>>();
        for (final Map<String, dynamic> item in episodes) {
          if (item['supported'] != true) continue;
          if (!_episodeMatches(item['name'].toString(), ep)) continue;
          final TvSource playSource = TvSource(
            id: '${source['siteKey']}_${source['id']}_${item['name']}',
            name: '${source['name']} · ${item['name']}',
            url: item['url'].toString(),
            kind: 'network',
            group: line['name'].toString(),
          );
          final List<TvSource> alternates = <TvSource>[];
          for (final Map<String, dynamic> alt in episodes) {
            if (alt == item || alt['supported'] != true) continue;
            alternates.add(TvSource(
              id: '${source['siteKey']}_${source['id']}_${alt['name']}',
              name: '${source['name']} · ${alt['name']}',
              url: alt['url'].toString(),
              kind: 'network',
              group: line['name'].toString(),
            ));
          }
          if (autoPlay) {
            TvActions.playRequest.value = <String, dynamic>{
              'source': playSource,
              'alternates': alternates,
              'at': DateTime.now().microsecondsSinceEpoch,
            };
          }
          return <String, dynamic>{
            'ok': true,
            'message': '已找到 ${source['name']} ${item['name']}${autoPlay ? '，正在播放' : ''}',
            'data': <String, dynamic>{
              'siteKey': source['siteKey'],
              'siteName': source['siteName'],
              'id': source['id'],
              'name': source['name'],
              'line': line['name'],
              'episode': item['name'],
              'url': item['url'],
              'autoPlay': autoPlay,
            },
          };
        }
      }
    }
    // 名称没匹配但给了集数：按第 N 集序号兜底（很多站点集名格式不统一）。
    if (number != null && number > 0) {
      for (final Map<String, dynamic> source in sources) {
        final List<Map<String, dynamic>> lines =
            (source['lines'] as List).cast<Map<String, dynamic>>();
        for (final Map<String, dynamic> line in lines) {
          final List<Map<String, dynamic>> episodes = (line['episodes'] as List)
              .cast<Map<String, dynamic>>()
              .where((Map<String, dynamic> e) => e['supported'] == true)
              .toList();
          if (episodes.length < number) continue;
          final Map<String, dynamic> item = episodes[number - 1];
          if (autoPlay) {
            TvActions.playRequest.value = <String, dynamic>{
              'source': TvSource(
                id: '${source['siteKey']}_${source['id']}_${item['name']}',
                name: '${source['name']} · ${item['name']}',
                url: item['url'].toString(),
                kind: 'network',
                group: line['name'].toString(),
              ),
              'at': DateTime.now().microsecondsSinceEpoch,
            };
          }
          return <String, dynamic>{
            'ok': true,
            'message': '已按第 $number 集定位到 ${source['name']} ${item['name']}',
            'data': <String, dynamic>{
              'siteKey': source['siteKey'],
              'siteName': source['siteName'],
              'id': source['id'],
              'name': source['name'],
              'line': line['name'],
              'episode': item['name'],
              'url': item['url'],
              'autoPlay': autoPlay,
            },
          };
        }
      }
    }
    return <String, dynamic>{
      'ok': false,
      'message': '没有找到 ${name.trim()} 的「$ep」或该集格式不受当前 iPhone 支持',
      'data': <String, dynamic>{},
    };
  }

  /// 打开详情页（远程与手动点封面走同一页面）。
  static Future<Map<String, dynamic>> detail({
    required String name,
    String id = '',
    String siteKey = '',
  }) async {
    final Map<String, dynamic> found = await findSources(
      name: name,
      id: id,
      siteKey: siteKey,
      limit: siteKey.isEmpty ? 6 : 1,
    );
    if (found['ok'] != true) return found;
    final Map<String, dynamic> first =
        ((found['data'] as Map)['sources'] as List<Map<String, dynamic>>).first;
    uiRequest.value = <String, dynamic>{
      'action': 'detail',
      'siteKey': first['siteKey'],
      'id': first['id'],
      'name': first['name'],
      'at': DateTime.now().microsecondsSinceEpoch,
    };
    return <String, dynamic>{
      'ok': true,
      'message': '已打开 ${first['name']} 详情页',
      'data': <String, dynamic>{
        'siteKey': first['siteKey'],
        'id': first['id'],
        'name': first['name'],
      },
    };
  }

  /// 收藏 / 取消收藏：不传 favorite 时按当前状态切换。
  static Future<Map<String, dynamic>> favorite({
    required String name,
    String id = '',
    String siteKey = '',
    String pic = '',
    bool? favorite,
  }) async {
    final String key = siteKey.isEmpty
        ? 'remote_${_norm(name)}'
        : '${siteKey}_${id.isEmpty ? _norm(name) : id}';
    final bool current = TvLibrary.isFavorite(key);
    final bool target = favorite ?? !current;
    if (target == current) {
      return <String, dynamic>{
        'ok': true,
        'message': target ? '已在收藏中' : '未收藏该影片',
        'data': <String, dynamic>{'favorite': current},
      };
    }
    final Map<String, dynamic> found = await findSources(
      name: name,
      id: id,
      siteKey: siteKey,
      limit: 1,
    );
    final List<Map<String, dynamic>> matched = found['ok'] == true
        ? (found['data'] as Map)['sources'] as List<Map<String, dynamic>>
        : <Map<String, dynamic>>[];
    final Map<String, dynamic>? first =
        matched.isEmpty ? null : matched.first;
    final TvLibraryItem item = TvLibraryItem(
      id: key,
      name: first?['name']?.toString() ?? name,
      vid: first?['id']?.toString() ?? id,
      siteKey: first?['siteKey']?.toString() ?? siteKey,
      siteName: first?['siteName']?.toString() ?? '',
      pic: first?['pic']?.toString() ?? pic,
      category: first?['category']?.toString() ?? '',
      year: first?['year']?.toString() ?? '',
      area: first?['area']?.toString() ?? '',
      tag: first?['tag']?.toString() ?? '',
    );
    final bool now = await TvLibrary.toggleFavorite(item);
    return <String, dynamic>{
      'ok': true,
      'message': now ? '已加入收藏' : '已取消收藏',
      'data': <String, dynamic>{'favorite': now, 'id': key},
    };
  }

  static Future<Map<String, dynamic>> history({bool clear = false}) async {
    if (clear) {
      await TvLibrary.clearHistory();
      return <String, dynamic>{
        'ok': true,
        'message': '已清空继续观看',
        'data': <String, dynamic>{
          'items': <Map<String, dynamic>>[],
          'count': 0,
        },
      };
    }
    final List<Map<String, dynamic>> items = TvLibrary.loadHistory()
        .map((TvLibraryItem i) => i.toJson())
        .toList();
    return <String, dynamic>{
      'ok': true,
      'message': '继续观看 ${items.length} 条',
      'data': <String, dynamic>{'items': items, 'count': items.length},
    };
  }

  static Map<String, dynamic> favorites() {
    final List<Map<String, dynamic>> items = TvLibrary.loadFavorites()
        .map((TvLibraryItem i) => i.toJson())
        .toList();
    return <String, dynamic>{
      'ok': true,
      'message': '收藏 ${items.length} 条',
      'data': <String, dynamic>{'items': items, 'count': items.length},
    };
  }

  static Map<String, dynamic> liveSearch(String keyword) {
    final String kw = _norm(keyword);
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
    if (kw.isNotEmpty) {
      for (final LiveChannel c in Subscription.loadChannels()) {
        if (_norm(c.name).contains(kw) || _norm(c.group).contains(kw)) {
          items.add(<String, dynamic>{
            'name': c.name,
            'group': c.group,
            'url': c.url,
          });
        }
      }
    }
    return <String, dynamic>{
      'ok': kw.isNotEmpty,
      'message': kw.isEmpty ? '频道搜索词不能为空' : '找到 ${items.length} 个频道',
      'data': <String, dynamic>{'items': items, 'count': items.length},
    };
  }

  /// 远程驱动界面：切站点、筛选、打开收藏/历史、横屏。
  static Map<String, dynamic> ui({
    required String action,
    Map<String, dynamic> params = const <String, dynamic>{},
  }) {
    final Map<String, dynamic> request = <String, dynamic>{
      'action': action,
      ...params,
      'at': DateTime.now().microsecondsSinceEpoch,
    };
    uiRequest.value = request;
    return <String, dynamic>{
      'ok': true,
      'message': '已下发界面指令：$action',
      'data': request,
    };
  }
}
