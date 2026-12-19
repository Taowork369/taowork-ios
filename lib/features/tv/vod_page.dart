import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'player_page.dart';
import 'subscription.dart';
import 'tv_actions.dart';
import 'tv_library.dart';
import 'tv_remote.dart';
import 'tv_source.dart';
import 'vod_detail_page.dart';

/// 点播主页：站点切换 + 分类 + 筛选 + 封面海报墙 + 全网搜索 + 继续观看。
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
  int _searchToken = 0;
  String _searchProgress = '';
  List<Map<String, dynamic>> _hits = <Map<String, dynamic>>[];

  String? _year;
  String? _area;
  String? _tag;
  List<TvLibraryItem> _history = <TvLibraryItem>[];
  List<TvLibraryItem> _favorites = <TvLibraryItem>[];

  @override
  void initState() {
    super.initState();
    Subscription.revision.addListener(_onSourcesChanged);
    TvRemote.uiRequest.addListener(_onRemoteUi);
    _sites = Subscription.loadSites();
    _refreshLibrary();
    if (_sites.isNotEmpty) _loadHome();
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onSourcesChanged);
    TvRemote.uiRequest.removeListener(_onRemoteUi);
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 小豆远程驱动点播页：切站点、筛选、刷新收藏/继续观看。
  void _onRemoteUi() {
    final Map<String, dynamic>? req = TvRemote.uiRequest.value;
    if (req == null || !mounted) return;
    final String action = req['action']?.toString() ?? '';
    if (action == 'site') {
      final String key = (req['key'] ?? req['siteKey'] ?? '').toString();
      final String name = (req['name'] ?? '').toString();
      int idx = _sites.indexWhere((MaccmsSite s) =>
          key.isNotEmpty ? s.key == key : s.name == name);
      if (idx < 0 && key.isNotEmpty) {
        idx = _sites.indexWhere((MaccmsSite s) => s.name == key);
      }
      if (idx < 0) {
        _snack('未找到该站点');
        return;
      }
      setState(() => _siteIndex = idx);
      _loadHome();
      return;
    }
    if (action == 'filter') {
      final String category = (req['category'] ?? '').toString();
      final Object? year = req['year'];
      final Object? area = req['area'];
      final Object? tag = req['tag'];
      setState(() {
        _year = year == null || year == '' ? null : year.toString();
        _area = area == null || area == '' ? null : area.toString();
        _tag = tag == null || tag == '' ? null : tag.toString();
      });
      if (category.isNotEmpty) _loadCategory(category);
      return;
    }
    if (action == 'history' || action == 'favorites') {
      _refreshLibrary();
      setState(() {});
      _snack(action == 'history' ? '已刷新继续观看' : '已刷新我的收藏');
    }
  }

  void _onSourcesChanged() {
    if (!mounted) return;
    setState(() {
      _sites = Subscription.loadSites();
      _siteIndex = 0;
      _home = null;
      _items = <VodItem>[];
      _error = null;
      _searching = false;
      _hits = <Map<String, dynamic>>[];
      _searchCtrl.clear();
      _page = 1;
      _pageCount = 1;
      _year = null;
      _area = null;
      _tag = null;
    });
    if (_sites.isNotEmpty) _loadHome();
  }

  void _refreshLibrary() {
    _history = TvLibrary.loadHistory();
    _favorites = TvLibrary.loadFavorites();
  }

  MaccmsSite? get _site =>
      _sites.isEmpty ? null : _sites[_siteIndex.clamp(0, _sites.length - 1)];

  Future<void> _loadHome() async {
    if (_sites.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _searching = false;
      _currentTid = '';
      _page = 1;
      _year = null;
      _area = null;
      _tag = null;
    });
    final Map<String, dynamic> result =
        await TvActions.loadHomeFast(_sites, start: _siteIndex);
    if (!mounted) return;
    if (result['ok'] != true) {
      setState(() {
        _loading = false;
        _error = result['message']?.toString() ?? '加载失败';
      });
      return;
    }
    final MaccmsSite site = result['site'] as MaccmsSite;
    final VodHome home = result['home'] as VodHome;
    setState(() {
      _siteIndex = _sites.indexWhere((MaccmsSite s) => s.key == site.key);
      if (_siteIndex < 0) _siteIndex = 0;
      _home = home;
      _items = home.items;
      _pageCount = home.pageCount < 1 ? 1 : home.pageCount;
      _loading = false;
    });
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
      _year = null;
      _area = null;
      _tag = null;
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
    final String kw = _searchCtrl.text.trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    final int token = ++_searchToken;
    setState(() {
      _searching = true;
      _loading = true;
      _error = null;
      _hits = <Map<String, dynamic>>[];
      _searchProgress = '正在连接源…';
    });
    final Map<String, dynamic> result = await TvActions.search(
      kw,
      onProgress: (int count, int total) {
        if (!mounted || token != _searchToken) return;
        setState(() {
          _hits = List<Map<String, dynamic>>.from(_hits);
          _searchProgress = '已搜 $total 个源 · 找到 $count 条';
        });
      },
    );
    if (!mounted || token != _searchToken) return;
    setState(() {
      _loading = false;
      _hits = (result['data']?['hits'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .toList();
      _error = _hits.isEmpty ? result['message']?.toString() : null;
      _searchProgress = result['message']?.toString() ?? '';
    });
  }

  void _clearSearch() {
    _searchToken++;
    setState(() {
      _searching = false;
      _hits = <Map<String, dynamic>>[];
      _searchCtrl.clear();
      _searchProgress = '';
    });
  }

  TvLibraryItem _libraryItem(
    String id,
    String name,
    String vid, {
    String pic = '',
    String category = '',
    String year = '',
    String area = '',
    String tag = '',
  }) {
    return TvLibraryItem(
      id: '${_site?.key ?? ''}_$id',
      name: name,
      vid: vid,
      siteKey: _site?.key ?? '',
      siteName: _site?.name ?? '',
      pic: pic,
      category: category,
      year: year,
      area: area,
      tag: tag,
    );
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

  void _openHit(Map<String, dynamic> hit) {
    final String key = (hit['siteKey'] ?? '').toString();
    final MaccmsSite? site = _sites.where((MaccmsSite s) => s.key == key).isEmpty
        ? null
        : _sites.firstWhere((MaccmsSite s) => s.key == key);
    if (site == null) return;
    final VodItem item = VodItem(
      id: (hit['id'] ?? '').toString(),
      name: (hit['name'] ?? '').toString(),
      pic: (hit['pic'] ?? '').toString(),
      remarks: (hit['remarks'] ?? '').toString(),
      category: (hit['category'] ?? '').toString(),
      year: (hit['year'] ?? '').toString(),
      area: (hit['area'] ?? '').toString(),
      tag: (hit['tag'] ?? '').toString(),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => VodDetailPage(site: site, item: item),
      ),
    );
  }

  void _openLibraryItem(TvLibraryItem item) {
    final MaccmsSite? site = _sites.where((MaccmsSite s) => s.key == item.siteKey).isEmpty
        ? null
        : _sites.firstWhere((MaccmsSite s) => s.key == item.siteKey);
    if (site == null) {
      _snack('该内容的源已删除，请重新导入订阅');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => VodDetailPage(
          site: site,
          item: VodItem(
            id: item.vid,
            name: item.name,
            pic: item.pic,
            remarks: item.category,
            category: item.category,
            year: item.year,
            area: item.area,
            tag: item.tag,
          ),
        ),
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<VodItem> get _visibleItems {
    return _items.where((VodItem item) {
      if (_year != null && item.year != _year) return false;
      if (_area != null && item.area != _area) return false;
      if (_tag != null && item.tag != _tag && item.category != _tag) return false;
      return true;
    }).toList();
  }

  List<String> _options(String Function(VodItem) pick) {
    final Set<String> values = <String>{};
    for (final VodItem item in _items) {
      final String v = pick(item).trim();
      if (v.isNotEmpty) values.add(v);
    }
    return values.take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_sites.isEmpty) return _emptySites();
    final List<VodItem> shown = _visibleItems;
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
            PageHeading(
              title: '点播',
              subtitle: '${_site?.name ?? ''} · 共 ${_sites.length} 个标准源',
            ),
            const SizedBox(height: 10),
            if (_history.isNotEmpty || _favorites.isNotEmpty) ...<Widget>[
              _librarySection(),
              const SizedBox(height: 12),
            ],
            _siteSelector(),
            const SizedBox(height: 10),
            _searchBar(),
            const SizedBox(height: 10),
            if (_searching) _searchHeader() else _categoryBar(),
            if (!_searching) _filterBar(),
            const SizedBox(height: 12),
            if (_loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: <Widget>[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 10),
                    Text(
                      _searching ? _searchProgress : '正在选择最快线路…',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.secondary(context),
                      ),
                    ),
                  ],
                ),
              )
            else if (_searching)
              _aggResultList()
            else if (_error != null)
              _errorView()
            else if (shown.isEmpty)
              _emptyResults()
            else
              _posterGrid(shown),
            if (!_searching && !_loading && _error == null && shown.isNotEmpty)
              _pagination(),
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
                Icon(Icons.live_tv_outlined,
                    size: 52, color: AppTokens.secondary(context)),
                const SizedBox(height: 14),
                Text(
                  '还没有点播源',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '请到「我的 → 订阅源」导入配置，应用会先检测再只加入可用站点。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTokens.secondary(context),
                  ),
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
                color: active
                    ? AppTokens.accent(context)
                    : AppTokens.softFill(context),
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
    final bool canSearch = _sites.any((MaccmsSite s) => s.searchable);
    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            enabled: canSearch,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: canSearch ? '全网聚合搜索影片、剧集…' : '当前源不支持搜索',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: AppTokens.softFill(context),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (_searching)
          AppSecondaryButton(
            text: '返回',
            compact: true,
            onPressed: _clearSearch,
          )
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
    return SectionTitle(
      title: '全网搜索结果',
      trailing: _searchProgress.isEmpty ? '${_hits.length} 条' : _searchProgress,
    );
  }

  Widget _categoryBar() {
    final List<VodCategory> cats = _home?.categories ?? <VodCategory>[];
    if (cats.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (BuildContext context, int i) {
          final VodCategory c = cats[i];
          final bool active = i == 0 ? _currentTid.isEmpty : _currentTid == c.id;
          return Pressable(
            onTap: () => _loadCategory(c.id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? AppTokens.accentSoft(context)
                    : AppTokens.softFill(context),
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

  Widget _filterBar() {
    final List<String> years = _options((VodItem e) => e.year);
    final List<String> areas = _options((VodItem e) => e.area);
    final List<String> tags = _options((VodItem e) => e.tag.isEmpty ? e.category : e.tag);
    if (years.isEmpty && areas.isEmpty && tags.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (years.isNotEmpty)
            _filterRow('年份', years, _year, (String? v) => setState(() => _year = v)),
          if (areas.isNotEmpty)
            _filterRow('地区', areas, _area, (String? v) => setState(() => _area = v)),
          if (tags.isNotEmpty)
            _filterRow('标签', tags, _tag, (String? v) => setState(() => _tag = v)),
        ],
      ),
    );
  }

  Widget _filterRow(
    String label,
    List<String> values,
    String? selected,
    ValueChanged<String?> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 34,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                label,
                style: TextStyle(fontSize: 11, color: AppTokens.secondary(context)),
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                _chip('全部', selected == null, () => onChanged(null)),
                for (final String v in values)
                  _chip(v, selected == v, () => onChanged(v)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, bool active, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTokens.accentSoft(context) : AppTokens.softFill(context),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: active
                ? AppTokens.accentInk(context)
                : AppTokens.secondary(context),
          ),
        ),
      ),
    );
  }

  Widget _librarySection() {
    final List<Widget> children = <Widget>[];
    if (_history.isNotEmpty) {
      children.add(SectionTitle(
        title: '继续观看',
        trailing: '${_history.length} 条',
      ));
      children.add(const SizedBox(height: 6));
      children.add(_libraryRow(_history));
      children.add(const SizedBox(height: 12));
    }
    if (_favorites.isNotEmpty) {
      children.add(SectionTitle(
        title: '我的收藏',
        trailing: '${_favorites.length} 条',
      ));
      children.add(const SizedBox(height: 6));
      children.add(_libraryRow(_favorites));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _libraryRow(List<TvLibraryItem> rows) {
    return SizedBox(
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: rows.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int i) {
          final TvLibraryItem item = rows[i];
          return Pressable(
            onTap: () => _openLibraryItem(item),
            child: SizedBox(
              width: 72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _cover(item.pic, item.name, 72, 72),
                  const SizedBox(height: 4),
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTokens.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _aggResultList() {
    if (_hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: Text(
            _error ?? _searchProgress ?? '没有找到内容',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
          ),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _hits.length,
      itemBuilder: (BuildContext context, int i) {
        final Map<String, dynamic> hit = _hits[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Pressable(
              onTap: () => _openHit(hit),
              child: Row(
                children: <Widget>[
                  _cover(
                    (hit['pic'] ?? '').toString(),
                    (hit['name'] ?? '').toString(),
                    46,
                    62,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          (hit['name'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTokens.primaryText(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${hit['siteName'] ?? ''} ${hit['category'] ?? ''} ${hit['year'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTokens.secondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _posterGrid(List<VodItem> items) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 14,
        childAspectRatio: 0.72,
      ),
      itemBuilder: (BuildContext context, int i) {
        final VodItem item = items[i];
        return Pressable(
          onTap: () => _openDetail(item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _cover(item.pic, item.name, 170, 190, badges: <String>[
                item.category,
                item.year,
                item.area,
              ]),
              const SizedBox(height: 6),
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTokens.primaryText(context),
                ),
              ),
              if (item.remarks.isNotEmpty)
                Text(
                  item.remarks,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTokens.secondary(context),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _cover(
    String url,
    String name,
    double width,
    double height, {
    List<String> badges = const <String>[],
  }) {
    final Widget image = url.isNotEmpty
        ? Image.network(
            url,
            fit: BoxFit.cover,
            cacheWidth: (width * 2).round(),
            cacheHeight: (height * 2).round(),
            filterQuality: FilterQuality.low,
            errorBuilder: (_, __, ___) => _coverPlaceholder(name, width, height),
          )
        : _coverPlaceholder(name, width, height);
    final List<String> labels = badges
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty && s != '0')
        .take(2)
        .toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            image,
            if (labels.isNotEmpty)
              Positioned(
                left: 6,
                bottom: 6,
                right: 6,
                child: Wrap(
                  spacing: 4,
                  children: labels
                      .map((String s) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xB3000000),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              s,
                              style: const TextStyle(
                                fontSize: 9,
                                color: Colors.white,
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _coverPlaceholder(String name, double width, double height) {
    const List<Color> palette = <Color>[
      Color(0xFF2C3E50),
      Color(0xFF3D5A80),
      Color(0xFF5E503F),
      Color(0xFF4A4E69),
      Color(0xFF355C7D),
    ];
    final Color base = palette[name.hashCode.abs() % palette.length];
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[base, Color(0xFF111827)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '影' : name.substring(0, 1),
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w600,
          color: Colors.white70,
        ),
      ),
    );
  }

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
            Icon(Icons.cloud_off_outlined,
                size: 40, color: AppTokens.secondary(context)),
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
