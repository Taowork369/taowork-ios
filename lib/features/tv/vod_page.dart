import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'subscription.dart';
import 'vod_detail_page.dart';

/// 点播主页：站点切换 + 分类 + 海报墙 + 搜索 + 分页。
class VodPage extends StatefulWidget {
  const VodPage({super.key});

  @override
  State<VodPage> createState() => _VodPageState();
}

class _VodPageState extends State<VodPage> {
  List<MaccmsSite> _sites = <MaccmsSite>[];
  int _siteIndex = 0;
  VodHome? _home;
  List<VodItem> _items = <VodItem>[];
  String _currentTid = '';
  int _page = 1;
  int _pageCount = 1;
  bool _loading = false;
  String? _error;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searching = false;
  List<VodItem> _searchResults = <VodItem>[];

  @override
  void initState() {
    super.initState();
    Subscription.revision.addListener(_onSourcesChanged);
    _sites = Subscription.loadSites();
    if (_sites.isNotEmpty) _loadHome();
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onSourcesChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 订阅导入成功后立即重建站点列表并拉首屏，不再停留在「还没有点播源」。
  void _onSourcesChanged() {
    if (!mounted) return;
    setState(() {
      _sites = Subscription.loadSites();
      _siteIndex = 0;
      _home = null;
      _items = <VodItem>[];
      _error = null;
      _searching = false;
      _searchResults = <VodItem>[];
      _searchCtrl.clear();
      _page = 1;
      _pageCount = 1;
    });
    if (_sites.isNotEmpty) _loadHome();
  }

  MaccmsSite? get _site => _sites.isEmpty ? null : _sites[_siteIndex.clamp(0, _sites.length - 1)];

  Future<void> _loadHome() async {
    final MaccmsSite? site = _site;
    if (site == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _searching = false;
      _currentTid = '';
      _page = 1;
    });
    try {
      final VodHome home = await Maccms.home(site);
      if (!mounted) return;
      setState(() {
        _home = home;
        _items = home.items;
        _pageCount = home.pageCount < 1 ? 1 : home.pageCount;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _loadCategory(String tid) async {
    final MaccmsSite? site = _site;
    if (site == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _searching = false;
      _currentTid = tid;
      _page = 1;
    });
    try {
      final List<VodItem> rows = await Maccms.list(site, tid, 1);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _loadPage(int pg) async {
    final MaccmsSite? site = _site;
    if (site == null || pg < 1 || pg > _pageCount) return;
    setState(() {
      _loading = true;
      _error = null;
      _page = pg;
    });
    try {
      final List<VodItem> rows = await Maccms.list(site, _currentTid, pg);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _search() async {
    final MaccmsSite? site = _site;
    final String kw = _searchCtrl.text.trim();
    if (site == null || kw.isEmpty || !site.searchable) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _loading = true;
      _error = null;
    });
    try {
      final List<VodItem> rows = await Maccms.search(site, kw);
      if (!mounted) return;
      setState(() {
        _searchResults = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '搜索失败：$e';
      });
    }
  }

  void _clearSearch() {
    setState(() {
      _searching = false;
      _searchResults = <VodItem>[];
      _searchCtrl.clear();
    });
  }

  void _openDetail(VodItem item) {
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
    if (_sites.isEmpty) return _emptySites();
    final List<VodItem> shown = _searching ? _searchResults : _items;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: ListView(
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(
            16,
            AppTokens.topContentPadding(context),
            16,
            AppTokens.bottomContentPadding(context),
          ),
          children: <Widget>[
            PageHeading(title: '点播', subtitle: '${_site?.name ?? ''} · 共 ${_sites.length} 个标准源'),
            _siteSelector(),
            const SizedBox(height: 10),
            _searchBar(),
            const SizedBox(height: 10),
            if (_searching) _searchHeader() else _categoryBar(),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _errorView()
            else if (shown.isEmpty)
              _emptyResults()
            else
              _posterGrid(shown),
            if (!_searching && !_loading && _error == null && shown.isNotEmpty) _pagination(),
          ],
        ),
      ),
    );
  }

  Widget _emptySites() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.live_tv_outlined, size: 52, color: AppTokens.secondary(context)),
                const SizedBox(height: 14),
                Text(
                  '还没有点播源',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppTokens.primaryText(context)),
                ),
                const SizedBox(height: 8),
                Text(
                  '请到「订阅」页导入配置，应用会自动提取其中的标准采集站。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _siteSelector() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _sites.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final bool active = i == _siteIndex;
          return Pressable(
            onTap: () {
              if (i == _siteIndex) return;
              setState(() => _siteIndex = i);
              _loadHome();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AppTokens.accent(context) : AppTokens.softFill(context),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _sites[i].name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? Colors.white : AppTokens.primaryText(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _searchBar() {
    final bool canSearch = _site?.searchable ?? false;
    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            enabled: canSearch,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: canSearch ? '搜索影片、剧集…' : '该源不支持搜索',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: AppTokens.softFill(context),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (_searching)
          AppSecondaryButton(text: '返回', compact: true, onPressed: _clearSearch)
        else
          AppSecondaryButton(
            text: '搜索',
            compact: true,
            onPressed: canSearch ? _search : null,
          ),
      ],
    );
  }

  Widget _searchHeader() {
    return SectionTitle(title: '搜索结果', trailing: '${_searchResults.length} 条');
  }

  Widget _categoryBar() {
    final List<VodCategory> cats = _home?.categories ?? <VodCategory>[];
    if (cats.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (BuildContext context, int i) {
          final VodCategory c = cats[i];
          final bool active = i == 0
              ? _currentTid.isEmpty
              : _currentTid == c.id;
          return Pressable(
            onTap: () => _loadCategory(c.id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AppTokens.accentSoft(context) : AppTokens.softFill(context),
                borderRadius: BorderRadius.circular(17),
              ),
              child: Text(
                c.name,
                style: TextStyle(
                  fontSize: 12,
                  color: active
                      ? AppTokens.accentInk(context)
                      : AppTokens.primaryText(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _posterGrid(List<VodItem> items) {
    const double gap = 10;
    final double width = (MediaQuery.of(context).size.width - 32 - gap) / 2;
    final List<VodItem> capped = items.length > 120 ? items.sublist(0, 120) : items;
    return Wrap(
      spacing: gap,
      runSpacing: 14,
      children: capped.map((VodItem item) {
        return SizedBox(
          width: width,
          child: Pressable(
            onTap: () => _openDetail(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: width,
                    height: width * 1.35,
                    child: item.pic.isNotEmpty
                        ? Image.network(
                            item.pic,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _placeholder(width * 1.35),
                            loadingBuilder: (BuildContext context, Widget child,
                                ImageChunkEvent? progress) {
                              if (progress == null) return child;
                              return _placeholder(width * 1.35);
                            },
                          )
                        : _placeholder(width * 1.35),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: AppTokens.primaryText(context)),
                ),
                if (item.remarks.isNotEmpty)
                  Text(
                    item.remarks,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: AppTokens.secondary(context)),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _placeholder(double height) => Container(
        height: height,
        color: AppTokens.softFill(context),
        alignment: Alignment.center,
        child: Icon(Icons.movie_outlined, size: 30, color: AppTokens.secondary(context)),
      );

  Widget _pagination() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AppSecondaryButton(
            text: '上一页',
            compact: true,
            onPressed: _page > 1 ? () => _loadPage(_page - 1) : null,
          ),
          const SizedBox(width: 14),
          Text(
            '$_page / $_pageCount',
            style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
          ),
          const SizedBox(width: 14),
          AppSecondaryButton(
            text: '下一页',
            compact: true,
            onPressed: _page < _pageCount ? () => _loadPage(_page + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_outlined, size: 40, color: AppTokens.secondary(context)),
            const SizedBox(height: 10),
            Text(
              _error ?? '加载失败',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
            const SizedBox(height: 14),
            AppSecondaryButton(text: '重试', onPressed: _loadHome),
          ],
        ),
      ),
    );
  }

  Widget _emptyResults() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Text(
          '没有找到内容',
          style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
        ),
      ),
    );
  }
}
