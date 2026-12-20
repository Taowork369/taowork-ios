import 'models.dart';

/// 站点解析抽象。第一版仅 MacCmsParser 实现；后续可加别的 scheme 而不动 UI。
abstract class SourceParser {
  String get scheme;

  Future<List<MediaCategory>> homeCategories();
  Future<List<MediaItem>> homeItems();
  Future<List<MediaItem>> category(String tid, int page);
  Future<List<MediaItem>> search(String keyword);
  Future<MediaDetail> detail(String id);
}
