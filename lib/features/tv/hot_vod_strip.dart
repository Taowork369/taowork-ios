import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'subscription.dart';
import 'tv_actions.dart';
import 'vod_detail_page.dart';

/// 娱乐页顶部「热播影视」横滑封面。
/// 取首个可用点播源的首屏条目，封面走 maccms.absolutePic 补全后的绝对 URL。
/// 无源 / 加载失败时整条隐藏，不占位、不打扰。
class HotVodStrip extends StatefulWidget {
  const HotVodStrip({super.key});

  @override
  State<HotVodStrip> createState() => _HotVodStripState();
}

class _HotVodStripState extends State<HotVodStrip> {
  List<VodItem> _items = <VodItem>[];
  MaccmsSite? _site;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    Subscription.revision.addListener(_onSourcesChanged);
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onSourcesChanged);
    super.dispose();
  }

  void _onSourcesChanged() => _load();

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _items = <VodItem>[];
    });
    final List<MaccmsSite> sites = Subscription.loadSites();
    if (sites.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final Map<String, dynamic> r = await TvActions.loadHomeFast(sites);
      if (!mounted) return;
      if (r['ok'] == true) {
        final VodHome home = r['home'] as VodHome;
        final List<VodItem> picked = home.items.take(12).toList();
        setState(() {
          _site = r['site'] as MaccmsSite;
          _items = picked;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _open(VodItem item) {
    final MaccmsSite? site = _site;
    if (site == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => VodDetailPage(site: site, item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color ink = AppTokens.isDark(context)
        ? AppTokens.darkText
        : AppTokens.lightText;
    if (_loading) {
      return const SizedBox(
        height: 150,
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '热播影视',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 148,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int i) {
              final VodItem item = _items[i];
              return GestureDetector(
                onTap: () => _open(item),
                child: SizedBox(
                  width: 104,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 104,
                          height: 116,
                          child: item.pic.isNotEmpty
                              ? Image.network(
                                  item.pic,
                                  fit: BoxFit.cover,
                                  cacheWidth: 208,
                                  cacheHeight: 232,
                                  errorBuilder: (_, __, ___) =>
                                      _placeholder(item.name),
                                )
                              : _placeholder(item.name),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _placeholder(String name) {
    return Container(
      color: const Color(0xFF1C1C1E),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '影' : name.substring(0, 1),
        style: const TextStyle(fontSize: 28, color: Colors.white54),
      ),
    );
  }
}
