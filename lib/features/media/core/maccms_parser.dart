import 'dart:convert';

import '../config.dart';
import 'http_client.dart';
import 'models.dart';
import 'parser.dart';

/// MacCms JSON 采集解析。ac=list 分类 / ac=detail 搜索详情 / 选集解析。
/// 保留旧 maccms.dart 已验证的字段映射与线路解析逻辑（仅 JSON 分支）。
class MacCmsParser implements SourceParser {
  MacCmsParser(this.api);

  final String api;

  @override
  String get scheme => 'maccms';

  Uri _endpoint(Map<String, String> params) {
    final Uri base = Uri.tryParse(api) ?? Uri.parse('http://127.0.0.1/');
    final Map<String, String> q = Map<String, String>.from(base.queryParameters);
    params.forEach((String k, String v) => q[k] = v);
    return base.replace(queryParameters: q);
  }

  Future<Map<String, dynamic>> _fetch(Map<String, String> params) async {
    final String raw = await MediaHttpClient.instance
        .getText(_endpoint(params).toString());
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('采集返回不是 JSON 对象');
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<List<MediaCategory>> homeCategories() async {
    final Map<String, dynamic> root = await _fetch(<String, String>{'ac': 'list'});
    return _asList(root['class']).whereType<Map>().map((dynamic e) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      return MediaCategory(
        id: _s(m['type_id'] ?? m['id']),
        name: _s(m['type_name'] ?? m['name'] ?? '全部'),
      );
    }).where((MediaCategory c) => c.id.isNotEmpty).toList();
  }

  @override
  Future<List<MediaItem>> homeItems() async {
    final Map<String, dynamic> root = await _fetch(<String, String>{'ac': 'list'});
    return _items(root);
  }

  @override
  Future<List<MediaItem>> category(String tid, int page) async {
    final Map<String, dynamic> root = await _fetch(<String, String>{
      'ac': 'list',
      'tid': tid,
      'pg': '$page',
    });
    return _items(root);
  }

  @override
  Future<List<MediaItem>> search(String keyword) async {
    final Map<String, dynamic> root = await _fetch(<String, String>{
      'ac': 'detail',
      'wd': keyword,
    });
    return _items(root);
  }

  @override
  Future<MediaDetail> detail(String id) async {
    final Map<String, dynamic> root = await _fetch(<String, String>{
      'ac': 'detail',
      'ids': id,
    });
    final List<dynamic> rows = _asList(root['list']);
    final Map<String, dynamic> m = rows.isEmpty || rows.first is! Map
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(rows.first as Map);
    return MediaDetail(
      id: id,
      name: _s(m['vod_name'] ?? m['name'] ?? '未命名'),
      pic: _s(m['vod_pic'] ?? m['pic']),
      content: _s(m['vod_content'] ?? m['content']),
      remarks: _s(m['vod_remarks'] ?? m['remarks']),
      category: _s(m['type_name'] ?? m['category']),
      year: _s(m['vod_year'] ?? m['year']),
      area: _s(m['vod_area'] ?? m['area']),
      actor: _s(m['vod_actor'] ?? m['actor']),
      director: _s(m['vod_director'] ?? m['director']),
      lines: parseLines(
        _s(m['vod_play_from'] ?? m['play_from']),
        _s(m['vod_play_url'] ?? m['play_url']),
      ),
    );
  }

  List<MediaItem> _items(Map<String, dynamic> root) {
    return _asList(root['list']).whereType<Map>().map((dynamic e) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      return MediaItem(
        id: _s(m['vod_id'] ?? m['id']),
        name: _s(m['vod_name'] ?? m['name'] ?? '未命名'),
        pic: _s(m['vod_pic'] ?? m['pic']),
        remarks: _s(m['vod_remarks'] ?? m['remarks'] ?? m['type_name'] ?? ''),
        category: _s(m['type_name'] ?? m['category']),
        year: _s(m['vod_year'] ?? m['year']),
        area: _s(m['vod_area'] ?? m['area']),
      );
    }).where((MediaItem v) => v.id.isNotEmpty).toList();
  }

  /// from = "线路A$$$线路B"; url = "第1集$http...#第2集$http...$$$..."
  /// 线路解析（包内可见，便于单测）。
  static List<MediaPlayLine> parseLines(String fromText, String urlText) {
    if (urlText.isEmpty) return <MediaPlayLine>[];
    final List<String> froms = fromText.split(r'$$$');
    final List<String> blocks = urlText.split(r'$$$');
    final List<MediaPlayLine> lines = <MediaPlayLine>[];
    for (int i = 0; i < blocks.length; i++) {
      final String lineName = (i < froms.length && froms[i].trim().isNotEmpty)
          ? froms[i].trim()
          : '线路 ${i + 1}';
      final List<MediaEpisode> eps = <MediaEpisode>[];
      for (final String seg in blocks[i].split('#')) {
        final String piece = seg.trim();
        if (piece.isEmpty) continue;
        final int dollar = piece.indexOf(r'$');
        final String epName =
            dollar > 0 ? piece.substring(0, dollar).trim() : '';
        final String epUrl =
            dollar >= 0 ? piece.substring(dollar + 1).trim() : piece;
        if (epUrl.isEmpty ||
            (!epUrl.startsWith('http') && !epUrl.startsWith('file'))) {
          continue;
        }
        eps.add(MediaEpisode(
          name: epName.isEmpty ? '第 ${eps.length + 1} 集' : epName,
          url: epUrl,
        ));
      }
      if (eps.isNotEmpty) lines.add(MediaPlayLine(name: lineName, episodes: eps));
    }
    return lines;
  }

  static List<dynamic> _asList(Object? v) => v is List ? v : <dynamic>[];
  static String _s(Object? v) => v == null ? '' : v.toString();
}
