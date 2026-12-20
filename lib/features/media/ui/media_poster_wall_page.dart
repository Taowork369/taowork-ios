import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';
import '../widgets/media_segmented_bar.dart';
import '../widgets/poster_card.dart';
import 'media_detail_page.dart';

/// 历史 / 收藏海报墙。
class MediaPosterWallPage extends StatefulWidget {
  const MediaPosterWallPage({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<MediaPosterWallPage> createState() => _MediaPosterWallPageState();
}

class _MediaPosterWallPageState extends State<MediaPosterWallPage> {
  late int _tab = widget.initialTab.clamp(0, 1);

  @override
  Widget build(BuildContext context) {
    return Consumer<MediaState>(
      builder: (BuildContext context, MediaState state, _) {
        final List<MediaItem> items = _tab == 0
            ? state.history
                .map((HistoryEntry e) => MediaItem(
                      id: e.id,
                      name: e.name,
                      pic: e.pic,
                      remarks: e.episode,
                      category: e.category,
                    ))
                .toList()
            : state.homeItems
                .where((MediaItem i) => state.favoriteIds.contains(i.id))
                .toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('历史与收藏'),
            actions: <Widget>[
              if (_tab == 0 && items.isNotEmpty)
                Semantics(
                  button: true,
                  label: '清空历史',
                  child: GestureDetector(
                    onTap: () async {
                      await state.clearHistory();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('历史已清空')),
                        );
                      }
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: MediaTokens.s4),
                      child: Icon(Icons.delete_outline),
                    ),
                  ),
                ),
            ],
          ),
          body: Column(
            children: <Widget>[
              MediaSegmentedBar(
                labels: const <String>['观看历史', '我的收藏'],
                selected: _tab,
                onChanged: (int i) => setState(() => _tab = i),
              ),
              const SizedBox(height: MediaTokens.s2),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          _tab == 0 ? '还没有观看记录' : '还没有收藏影片',
                          style: TextStyle(
                            fontSize: MediaTokens.captionSize,
                            color: MediaTokens.secondaryText(context),
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MediaTokens.pageMargin,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: MediaTokens.s3,
                          mainAxisSpacing: MediaTokens.s3,
                          childAspectRatio: MediaTokens.posterAspect * 0.82,
                        ),
                        itemCount: items.length,
                        itemBuilder: (BuildContext context, int i) {
                          final MediaItem item = items[i];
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
      },
    );
  }
}
