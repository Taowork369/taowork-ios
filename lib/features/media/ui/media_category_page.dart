import 'package:flutter/material.dart';

import '../config.dart';
import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';
import '../widgets/poster_card.dart';
import 'media_detail_page.dart';

/// 分类分页列表：懒加载 + 滚动预取下一页。
class MediaCategoryPage extends StatefulWidget {
  const MediaCategoryPage({
    super.key,
    required this.category,
    required this.state,
  });

  final MediaCategory category;
  final MediaState state;

  @override
  State<MediaCategoryPage> createState() => _MediaCategoryPageState();
}

class _MediaCategoryPageState extends State<MediaCategoryPage> {
  final List<MediaItem> _items = <MediaItem>[];
  int _page = 1;
  bool _loading = false;
  bool _exhausted = false;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _exhausted) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final List<MediaItem> rows =
        await widget.state.category(widget.category.id, _page);
    if (!mounted) return;
    if (rows.isEmpty) {
      setState(() {
        _loading = false;
        _exhausted = true;
      });
      return;
    }
    setState(() {
      _items.addAll(rows);
      _page++;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.category.name)),
      body: GridView.builder(
        controller: _scroll,
        padding: const EdgeInsets.all(MediaTokens.pageMargin),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: MediaTokens.s3,
          mainAxisSpacing: MediaTokens.s3,
          childAspectRatio: MediaTokens.posterAspect * 0.82,
        ),
        itemCount: _items.length + (_loading ? 1 : 0),
        itemBuilder: (BuildContext context, int i) {
          if (i >= _items.length) {
            return const Center(child: CircularProgressIndicator());
          }
          final MediaItem item = _items[i];
          return PosterCard(
            item: item,
            showSubtitle: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MediaDetailPage(item: item),
              ),
            ),
          );
        },
      ),
    );
  }
}
