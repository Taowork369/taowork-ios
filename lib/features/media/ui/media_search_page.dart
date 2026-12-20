import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';
import '../widgets/poster_card.dart';
import 'media_detail_page.dart';

/// 独立搜索页。搜索结果卡片与其它页面共用 PosterCard（2:3 比例一致）。
class MediaSearchPage extends StatefulWidget {
  const MediaSearchPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<MediaSearchPage> createState() => _MediaSearchPageState();
}

class _MediaSearchPageState extends State<MediaSearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  final List<MediaItem> _results = <MediaItem>[];
  bool _loading = false;
  bool _searched = false;
  String _lastKeyword = '';

  @override
  void initState() {
    super.initState();
    _ctrl.text = widget.initialQuery;
    if (widget.initialQuery.isNotEmpty) _search(widget.initialQuery);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String keyword) async {
    final String kw = keyword.trim();
    if (kw.isEmpty || kw == _lastKeyword) return;
    _lastKeyword = kw;
    setState(() {
      _loading = true;
      _searched = true;
    });
    final List<MediaItem> rows =
        await context.read<MediaState>().search(kw);
    if (!mounted) return;
    setState(() {
      _results
        ..clear()
        ..addAll(rows);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('搜索')),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MediaTokens.pageMargin,
              vertical: MediaTokens.s2,
            ),
            child: TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              decoration: InputDecoration(
                hintText: '输入片名搜索',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _ctrl.text.isEmpty
                    ? null
                    : Semantics(
                        button: true,
                        label: '清空',
                        child: GestureDetector(
                          onTap: () {
                            _ctrl.clear();
                            setState(() {});
                          },
                          child: const Icon(Icons.close),
                        ),
                      ),
                filled: true,
                fillColor: MediaTokens.surface(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(MediaTokens.s6),
              child: CircularProgressIndicator(),
            )
          else if (_searched && _results.isEmpty)
            Padding(
              padding: const EdgeInsets.all(MediaTokens.s8),
              child: Text(
                '没有找到相关影片',
                style: TextStyle(
                  fontSize: MediaTokens.captionSize,
                  color: MediaTokens.secondaryText(context),
                ),
              ),
            )
          else
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: MediaTokens.pageMargin,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: MediaTokens.s3,
                  mainAxisSpacing: MediaTokens.s3,
                  childAspectRatio: MediaTokens.posterAspect * 0.82,
                ),
                itemCount: _results.length,
                itemBuilder: (BuildContext context, int i) {
                  final MediaItem item = _results[i];
                  return PosterCard(
                    item: item,
                    showSubtitle: false,
                    cacheWidth: MediaConfig.posterCacheWidth,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MediaDetailPage(item: item),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
