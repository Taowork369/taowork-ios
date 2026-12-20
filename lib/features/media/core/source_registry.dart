import '../../../core/storage.dart';
import '../config.dart';
import 'http_client.dart';
import 'maccms_parser.dart';
import 'models.dart';
import 'parser.dart';

/// 源增删改查 + 当前源 + 连通测试。只用 media_sources。
class SourceRegistry {
  SourceRegistry._();
  static final SourceRegistry instance = SourceRegistry._();

  List<MediaSource> _sources = <MediaSource>[];
  String _activeId = '';

  List<MediaSource> get sources => List<MediaSource>.unmodifiable(_sources);
  String get activeId => _activeId;
  MediaSource? get active {
    if (_sources.isEmpty) return null;
    for (final MediaSource s in _sources) {
      if (s.id == _activeId && s.enabled) return s;
    }
    for (final MediaSource s in _sources) {
      if (s.enabled) return s;
    }
    return null;
  }

  SourceParser? get parser {
    final MediaSource? s = active;
    if (s == null || s.api.isEmpty) return null;
    return MacCmsParser(s.api);
  }

  Future<void> load() async {
    final List<Map<String, dynamic>> rows =
        Storage.getJsonList(MediaConfig.kSources);
    _sources = rows
        .map((Map<String, dynamic> j) => MediaSource.fromJson(j))
        .where((MediaSource s) => s.api.isNotEmpty)
        .toList();
    final String? saved = Storage.getString('media_active_source');
    _activeId = saved ?? (_sources.isEmpty ? '' : _sources.first.id);
  }

  Future<void> add(MediaSource s) async {
    if (s.api.isEmpty) return;
    if (_sources.any((MediaSource x) => x.api == s.api)) return;
    _sources.add(s);
    if (_activeId.isEmpty) _activeId = s.id;
    await _persist();
  }

  Future<void> addMany(List<MediaSource> list) async {
    for (final MediaSource s in list) {
      if (s.api.isEmpty) continue;
      if (_sources.any((MediaSource x) => x.api == s.api)) continue;
      _sources.add(s);
    }
    if (_activeId.isEmpty && _sources.isNotEmpty) _activeId = _sources.first.id;
    await _persist();
  }

  Future<bool> delete(String id) async {
    final int before = _sources.length;
    _sources.removeWhere((MediaSource s) => s.id == id);
    final bool changed = _sources.length < before;
    if (!changed) return false;
    if (_activeId == id) {
      _activeId = _sources.isEmpty ? '' : _sources.first.id;
    }
    await _persist();
    return true;
  }

  Future<void> clear() async {
    _sources = <MediaSource>[];
    _activeId = '';
    await _persist();
  }

  Future<void> setActive(String id) async {
    if (!_sources.any((MediaSource s) => s.id == id)) return;
    _activeId = id;
    await Storage.setString('media_active_source', id);
  }

  Future<bool> test(String id) async {
    final MediaSource s = _sources.firstWhere(
      (MediaSource x) => x.id == id,
      orElse: () => MediaSource(id: '', name: '', api: ''),
    );
    if (s.api.isEmpty) return false;
    return MediaHttpClient.instance.test(s.api);
  }

  Future<void> _persist() async {
    await Storage.setJsonList(
      MediaConfig.kSources,
      _sources.map((MediaSource s) => s.toJson()).toList(),
    );
    await Storage.setString('media_active_source', _activeId);
  }
}
