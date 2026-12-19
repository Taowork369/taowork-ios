import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/native_service.dart';

/// maccms 标准采集协议引擎（V10 JSON / XML）。
/// 只做通用协议解析，不内置、不预置任何站点地址；站点全部由用户导入。
/// 零新依赖：dart:io HttpClient + dart:convert。

/// 一个标准采集站点（来自订阅配置里 type=0/1 的条目）。
class MaccmsSite {
  MaccmsSite({
    required this.key,
    required this.name,
    required this.api,
    required this.type,
    this.searchable = true,
  });

  final String key;
  final String name;
  final String api;
  /// 0 = XML 采集，1 = JSON 采集。
  final int type;
  final bool searchable;

  bool get isXml => type == 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key': key,
        'name': name,
        'api': api,
        'type': type,
        'searchable': searchable,
      };

  factory MaccmsSite.fromJson(Map<String, dynamic> j) => MaccmsSite(
        key: (j['key'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        api: (j['api'] ?? '').toString(),
        type: (j['type'] is num) ? (j['type'] as num).toInt() : 1,
        // 社区配置常省略 searchable；缺省按可搜索处理，只有明确写 0/false 才跳过。
        searchable: j['searchable'] != 0 &&
            j['searchable'] != false &&
            j['searchable'] != '0',
      );
}

/// 分类。
class VodCategory {
  VodCategory({required this.id, required this.name});
  final String id;
  final String name;
}

/// 列表条目。
class VodItem {
  VodItem({
    required this.id,
    required this.name,
    this.pic = '',
    this.remarks = '',
    this.category = '',
    this.year = '',
    this.area = '',
    this.tag = '',
    this.actor = '',
    this.director = '',
  });
  final String id;
  final String name;
  final String pic;
  final String remarks;
  final String category;
  final String year;
  final String area;
  final String tag;
  final String actor;
  final String director;
}

/// 单集。
class VodEpisode {
  VodEpisode({required this.name, required this.url});
  final String name;
  final String url;
}

/// 一条播放线路。
class VodPlayLine {
  VodPlayLine({required this.name, required this.episodes});
  final String name;
  final List<VodEpisode> episodes;
}

/// 详情。
class VodDetail {
  VodDetail({
    required this.name,
    this.pic = '',
    this.content = '',
    this.remarks = '',
    this.category = '',
    this.year = '',
    this.area = '',
    this.tag = '',
    this.actor = '',
    this.director = '',
    required this.lines,
  });
  final String name;
  final String pic;
  final String content;
  final String remarks;
  final String category;
  final String year;
  final String area;
  final String tag;
  final String actor;
  final String director;
  final List<VodPlayLine> lines;
}

/// 首页（分类 + 首屏列表）。
class VodHome {
  VodHome({
    required this.categories,
    required this.items,
    this.pageCount = 1,
  });
  final List<VodCategory> categories;
  final List<VodItem> items;
  final int pageCount;
}

class _CacheEntry {
  const _CacheEntry(this.value, this.at);

  final Object value;
  final DateTime at;
}

class Maccms {
  /// 短 TTL 内存缓存：同一站点首页/分类/搜索连续切换时直接复用，
  /// 避免重复 JSON 解码与网络等待。导入新源时统一 clearCache。
  static final Map<String, _CacheEntry> _cache = <String, _CacheEntry>{};
  static const Duration _listTtl = Duration(minutes: 3);
  static const Duration _searchTtl = Duration(seconds: 30);
  static const Duration _detailTtl = Duration(minutes: 5);

  static void clearCache() => _cache.clear();

  static String _cacheKey(MaccmsSite site, String action,
      [String extra = '']) =>
      '${site.type}|${site.api}|$action|$extra';

  static T? _cached<T>(String key, Duration ttl) {
    final _CacheEntry? e = _cache[key];
    if (e == null) return null;
    if (DateTime.now().difference(e.at) > ttl) {
      _cache.remove(key);
      return null;
    }
    return e.value is T ? e.value as T : null;
  }

  static void _remember(String key, Object value) =>
      _cache[key] = _CacheEntry(value, DateTime.now());

  /// 下载纯文本，带连接/读取超时。
  /// 关键：先按字节读取，再按响应头 charset 解码；GBK/GB18030 交给 iOS
  /// NSString 解码，彻底解决采集站中文乱码。失败抛异常由调用方处理。
  static Future<String> fetchText(
    String url, {
    Map<String, String>? headers,
  }) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) throw const FormatException('无效地址');
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    // 用户自导入的影视源大量使用自签证书；仅 TV 网络层放宽证书校验，
    // 避免 iPhone 上明明地址可访问却被证书拦截。
    client.badCertificateCallback =
        (X509Certificate cert, String host, int port) => true;
    try {
      final HttpClientRequest req = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      req.headers.set(HttpHeaders.userAgentHeader, 'okhttp/3.12.13');
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      headers?.forEach((String k, String v) => req.headers.set(k, v));
      req.persistentConnection = false;
      final HttpClientResponse resp =
          await req.close().timeout(const Duration(seconds: 8));
      final List<int> bytes = await resp
          .fold<List<int>>(<int>[], (List<int> acc, List<int> chunk) {
        acc.addAll(chunk);
        return acc;
      }).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      return await _decodeBytes(
        bytes,
        _charsetFrom(resp.headers.value(HttpHeaders.contentTypeHeader)),
      );
    } finally {
      client.close(force: true);
    }
  }

  static String? _charsetFrom(String? contentType) {
    if (contentType == null || contentType.isEmpty) return null;
    final RegExpMatch? m = RegExp(r'charset\s*=\s*"?([^;"\s]+)', caseSensitive: false)
        .firstMatch(contentType);
    return m?.group(1);
  }

  static bool _isUtf8(String charset) {
    final String c = charset.toLowerCase().replaceAll('-', '').replaceAll('_', '');
    return c == 'utf8' || c == 'unicode11utf8';
  }

  static Future<String> _decodeBytes(List<int> bytes, String? charset) async {
    final Uint8List data = Uint8List.fromList(bytes);
    final String? clean = charset?.trim().replaceAll('"', '').replaceAll("'", '');
    if (clean == null || clean.isEmpty || _isUtf8(clean)) {
      try {
        return _stripBom(utf8.decode(data, allowMalformed: false));
      } on FormatException {
        // 响应头说 utf-8，但字节其实是 GBK：继续走原生解码。
      }
    }
    final String? native =
        await NativeService.decodeText(data, charset: clean);
    if (native != null) return _stripBom(native);
    try {
      return _stripBom(utf8.decode(data, allowMalformed: true));
    } catch (_) {
      return String.fromCharCodes(data);
    }
  }

  static String _stripBom(String text) =>
      text.startsWith('\uFEFF') ? text.substring(1) : text;

  static Uri _endpoint(MaccmsSite site, Map<String, String> params) {
    final Uri base = Uri.tryParse(site.api) ?? Uri.parse('http://127.0.0.1/');
    final Map<String, String> q = Map<String, String>.from(base.queryParameters);
    params.forEach((String k, String v) => q[k] = v);
    return base.replace(queryParameters: q);
  }

  /// 首页：ac=list，返回分类 + 首屏列表。
  static Future<VodHome> home(MaccmsSite site) async {
    final String key = _cacheKey(site, 'home');
    final VodHome? hit = _cached<VodHome>(key, _listTtl);
    if (hit != null) return hit;
    final String raw = await fetchText(_endpoint(site, <String, String>{'ac': 'list'}).toString());
    final VodHome result = site.isXml
        ? _homeXml(raw, site.api)
        : _homeJson(raw, site.api);
    _remember(key, result);
    return result;
  }

  /// 分类分页列表：ac=list&tid=&pg=。
  static Future<List<VodItem>> list(MaccmsSite site, String tid, int pg) async {
    final String key = _cacheKey(site, 'list', '$tid|$pg');
    final List<VodItem>? hit = _cached<List<VodItem>>(key, _listTtl);
    if (hit != null) return hit;
    final String raw = await fetchText(_endpoint(site, <String, String>{
      'ac': 'list',
      'tid': tid,
      'pg': '$pg',
    }).toString());
    final List<VodItem> result = site.isXml
        ? _itemsXml(raw, site.api)
        : _itemsJson(raw, site.api);
    _remember(key, result);
    return result;
  }

  /// 搜索：ac=detail&wd=。
  static Future<List<VodItem>> search(MaccmsSite site, String wd) async {
    final String key = _cacheKey(site, 'search', wd);
    final List<VodItem>? hit = _cached<List<VodItem>>(key, _searchTtl);
    if (hit != null) return hit;
    final String raw = await fetchText(_endpoint(site, <String, String>{
      'ac': 'detail',
      'wd': wd,
    }).toString());
    final List<VodItem> result = site.isXml
        ? _itemsXml(raw, site.api)
        : _itemsJson(raw, site.api);
    _remember(key, result);
    return result;
  }

  /// 详情：ac=detail&ids=。
  static Future<VodDetail> detail(MaccmsSite site, String id) async {
    final String key = _cacheKey(site, 'detail', id);
    final VodDetail? hit = _cached<VodDetail>(key, _detailTtl);
    if (hit != null) return hit;
    final String raw = await fetchText(_endpoint(site, <String, String>{
      'ac': 'detail',
      'ids': id,
    }).toString());
    final VodDetail result = site.isXml
        ? _detailXml(raw, id, site.api)
        : _detailJson(raw, id, site.api);
    _remember(key, result);
    return result;
  }

  // ---------- JSON 解析 ----------

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static List<dynamic> _asList(Object? v) =>
      v is List ? v : <dynamic>[];

  static String _s(Object? v) => v == null ? '' : v.toString();

  /// 把采集站返回的封面补全为绝对 URL。
  /// 很多 maccms 站点的 vod_pic 是相对路径（/upload/xxx.jpg 或 upload/xxx.jpg），
  /// Image.network 无法直接加载相对路径，必须以站点 api 的 origin 为基准补全。
  /// 已经是 http(s) 的原样返回；协议相对（//host/...）补 https:。
  static String absolutePic(String pic, String api) {
    final String p = pic.trim();
    if (p.isEmpty) return '';
    if (p.startsWith('http://') || p.startsWith('https://')) return p;
    final Uri? base = Uri.tryParse(api);
    if (base == null) return p;
    final String origin = '${base.scheme}://${base.host}${base.hasPort ? ':${base.port}' : ''}';
    if (p.startsWith('//')) return '${base.scheme}:$p';
    if (p.startsWith('/')) return origin + p;
    return '$origin/$p';
  }

  static int _i(Object? v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  static VodHome _homeJson(String raw, String api) {
    final Map<String, dynamic> root = _asMap(jsonDecode(raw));
    final List<VodCategory> cats = _asList(root['class']).map((dynamic e) {
      final Map<String, dynamic> m = _asMap(e);
      return VodCategory(
        id: _s(m['type_id'] ?? m['id']),
        name: _s(m['type_name'] ?? m['name'] ?? '全部'),
      );
    }).toList();
    return VodHome(
      categories: cats,
      items: _itemsJson(raw, api),
      pageCount: _i(root['pagecount']).clamp(1, 999),
    );
  }

  static List<VodItem> _itemsJson(String raw, String api) {
    final Map<String, dynamic> root = _asMap(jsonDecode(raw));
    return _asList(root['list']).map((dynamic e) {
      final Map<String, dynamic> m = _asMap(e);
      return VodItem(
        id: _s(m['vod_id'] ?? m['id']),
        name: _s(m['vod_name'] ?? m['name'] ?? '未命名'),
        pic: absolutePic(_s(m['vod_pic'] ?? m['pic']), api),
        remarks: _s(m['vod_remarks'] ?? m['remarks'] ?? m['type_name'] ?? ''),
        category: _s(m['type_name'] ?? m['category'] ?? m['vod_class'] ?? ''),
        year: _s(m['vod_year'] ?? m['year'] ?? ''),
        area: _s(m['vod_area'] ?? m['area'] ?? ''),
        tag: _s(m['vod_tag'] ?? m['tag'] ?? m['vod_class'] ?? ''),
        actor: _s(m['vod_actor'] ?? m['actor'] ?? ''),
        director: _s(m['vod_director'] ?? m['director'] ?? ''),
      );
    }).where((VodItem v) => v.id.isNotEmpty).toList();
  }

  static VodDetail _detailJson(String raw, String fallbackId, String api) {
    final Map<String, dynamic> root = _asMap(jsonDecode(raw));
    final List<dynamic> rows = _asList(root['list']);
    final Map<String, dynamic> m =
        rows.isEmpty ? <String, dynamic>{} : _asMap(rows.first);
    return VodDetail(
      name: _s(m['vod_name'] ?? m['name'] ?? '未命名'),
      pic: absolutePic(_s(m['vod_pic'] ?? m['pic']), api),
      content: _s(m['vod_content'] ?? m['content']),
      remarks: _s(m['vod_remarks'] ?? m['remarks']),
      category: _s(m['type_name'] ?? m['category'] ?? m['vod_class'] ?? ''),
      year: _s(m['vod_year'] ?? m['year'] ?? ''),
      area: _s(m['vod_area'] ?? m['area'] ?? ''),
      tag: _s(m['vod_tag'] ?? m['tag'] ?? m['vod_class'] ?? ''),
      actor: _s(m['vod_actor'] ?? m['actor'] ?? ''),
      director: _s(m['vod_director'] ?? m['director'] ?? ''),
      lines: _parseLines(
        _s(m['vod_play_from'] ?? m['play_from']),
        _s(m['vod_play_url'] ?? m['play_url']),
      ),
    );
  }

  // ---------- XML 解析（maccms at/xml 格式） ----------

  static String _tag(String xml, String name) {
    final RegExp re = RegExp('<$name[^>]*>([\\s\\S]*?)</$name>');
    return re.firstMatch(xml)?.group(1)?.trim() ?? '';
  }

  static List<String> _tags(String xml, String name) {
    final RegExp re = RegExp('<$name[^>]*>([\\s\\S]*?)</$name>');
    return re.allMatches(xml).map((RegExpMatch m) => m.group(1)?.trim() ?? '').toList();
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll(RegExp(r'<[^>]+>'), '');

  static VodHome _homeXml(String raw, String api) {
    final String classBlock = _tag(raw, 'class');
    final List<VodCategory> cats = <VodCategory>[];
    final RegExp tyRe = RegExp(r'<ty[^>]*id="([^"]*)"[^>]*>([\s\S]*?)</ty>');
    for (final RegExpMatch m in tyRe.allMatches(classBlock)) {
      cats.add(VodCategory(
        id: m.group(1) ?? '',
        name: _unescape(m.group(2) ?? '全部'),
      ));
    }
    return VodHome(
      categories: cats,
      items: _itemsXml(raw, api),
      pageCount: _i(_tag(raw, 'pagecount')),
    );
  }

  static List<VodItem> _itemsXml(String raw, String api) {
    final String listBlock = _tag(raw, 'list');
    final List<String> videos = _tags(listBlock, 'video');
    return videos.map((String v) {
      return VodItem(
        id: _unescape(_tag(v, 'id')),
        name: _unescape(_tag(v, 'name')),
        pic: absolutePic(_unescape(_tag(v, 'pic')), api),
        remarks: _unescape(_tag(v, 'remarks')),
        category: _unescape(_tag(v, 'type_name')),
        year: _unescape(_tag(v, 'year')),
        area: _unescape(_tag(v, 'area')),
        tag: _unescape(_tag(v, 'tag')),
        actor: _unescape(_tag(v, 'actor')),
        director: _unescape(_tag(v, 'director')),
      );
    }).where((VodItem v) => v.id.isNotEmpty).toList();
  }

  static VodDetail _detailXml(String raw, String fallbackId, String api) {
    final List<String> videos = _tags(_tag(raw, 'list'), 'video');
    final String v = videos.isEmpty ? '' : videos.first;
    return VodDetail(
      name: _unescape(_tag(v, 'name')),
      pic: absolutePic(_unescape(_tag(v, 'pic')), api),
      content: _unescape(_tag(v, 'content')),
      remarks: _unescape(_tag(v, 'remarks')),
      category: _unescape(_tag(v, 'type_name')),
      year: _unescape(_tag(v, 'year')),
      area: _unescape(_tag(v, 'area')),
      tag: _unescape(_tag(v, 'tag')),
      actor: _unescape(_tag(v, 'actor')),
      director: _unescape(_tag(v, 'director')),
      lines: _parseLines(
        _unescape(_tag(v, 'play_from')),
        _unescape(_tag(v, 'play_url')),
      ),
    );
  }

  // ---------- 播放线路解析 ----------

  /// maccms 线路格式：
  /// from = "线路A$$$线路B"
  /// url  = "第1集$http...#第2集$http...$$$第1集$http..."
  static List<VodPlayLine> _parseLines(String fromText, String urlText) {
    if (urlText.isEmpty) return <VodPlayLine>[];
    final List<String> froms = fromText.split(RegExp(r'\$\$\$'));
    final List<String> blocks = urlText.split(RegExp(r'\$\$\$'));
    final List<VodPlayLine> lines = <VodPlayLine>[];
    for (int i = 0; i < blocks.length; i++) {
      final String lineName = (i < froms.length && froms[i].trim().isNotEmpty)
          ? froms[i].trim()
          : '线路 ${i + 1}';
      final List<VodEpisode> eps = <VodEpisode>[];
      for (final String seg in blocks[i].split('#')) {
        final String piece = seg.trim();
        if (piece.isEmpty) continue;
        final int dollar = piece.indexOf('\$');
        final String epName = dollar > 0 ? piece.substring(0, dollar).trim() : '';
        final String epUrl = dollar >= 0 ? piece.substring(dollar + 1).trim() : piece;
        if (epUrl.isEmpty ||
            (!epUrl.startsWith('http') && !epUrl.startsWith('file'))) {
          continue;
        }
        eps.add(VodEpisode(
          name: epName.isEmpty ? '第 ${eps.length + 1} 集' : epName,
          url: epUrl,
        ));
      }
      if (eps.isNotEmpty) {
        lines.add(VodPlayLine(name: lineName, episodes: eps));
      }
    }
    return lines;
  }
}
