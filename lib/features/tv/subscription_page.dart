import 'package:flutter/material.dart';

import '../../widgets/molecular_effects.dart';
import '../../widgets/ui.dart';
import 'maccms.dart';
import 'subscription.dart';

/// 订阅导入页：支持三种输入
/// 1) tvbox 配置地址（如 jsm.json，自动镜像重试）
/// 2) 直接粘贴配置 JSON 文本
/// 3) 单个 maccms 采集接口地址
/// 导入后自动提取标准采集站 + 直播源，并通知点播/直播页立即刷新。
class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key, this.onImported});

  /// true = 导入到了点播源；false = 只导入到直播源。
  final ValueChanged<bool>? onImported;

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  static const String _sampleConfigUrl =
      'https://raw.githubusercontent.com/qist/tvbox/master/jsm.json';

  final TextEditingController _urlCtrl = TextEditingController();
  bool _loading = false;
  String? _message;
  List<MaccmsSite> _savedSites = Subscription.loadSites();
  List<String> _savedLiveUrls = Subscription.loadLiveUrls();
  String _savedName = Subscription.getName();

  @override
  void initState() {
    super.initState();
    Subscription.revision.addListener(_onSourcesChanged);
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onSourcesChanged);
    _urlCtrl.dispose();
    super.dispose();
  }

  void _onSourcesChanged() {
    if (!mounted) return;
    setState(() {
      _savedSites = Subscription.loadSites();
      _savedLiveUrls = Subscription.loadLiveUrls();
      _savedName = Subscription.getName();
    });
  }

  bool _looksLikeSingleApi(String text) {
    final String lower = text.toLowerCase();
    return lower.contains('api.php/provide/vod') ||
        lower.contains('/api/maccms') ||
        lower.contains('/api/provide/vod') ||
        lower.endsWith('.xml');
  }

  /// raw.githubusercontent.com 在部分网络会被重置，按顺序尝试 CDN 镜像。
  List<String> _candidateUrls(String input) {
    final Uri? uri = Uri.tryParse(input);
    if (uri == null || uri.host != 'raw.githubusercontent.com') {
      return <String>[input];
    }
    final List<String> parts =
        uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (parts.length < 4) return <String>[input];
    final String owner = parts[0];
    final String repo = parts[1];
    final String ref = parts[2];
    final String file = parts.sublist(3).join('/');
    return <String>[
      input,
      'https://cdn.jsdelivr.net/gh/$owner/$repo@$ref/$file',
      'https://fastly.jsdelivr.net/gh/$owner/$repo@$ref/$file',
      'https://github.com/$owner/$repo/raw/$ref/$file',
      'https://ghproxy.net/https://raw.githubusercontent.com/$owner/$repo/$ref/$file',
    ];
  }

  Future<String> _fetchWithFallback(String input) async {
    final List<String> errors = <String>[];
    for (final String url in _candidateUrls(input)) {
      try {
        return await Maccms.fetchText(url);
      } catch (e) {
        errors.add('· $e');
      }
    }
    throw Exception("全部地址均失败：\n${errors.join('\n')}");
  }

  Future<void> _import() async {
    final String input = _urlCtrl.text.trim();
    if (input.isEmpty) {
      setState(() => _message = '请输入配置地址、接口地址，或直接粘贴配置 JSON');
      return;
    }

    setState(() {
      _loading = true;
      _message = null;
    });

    try {
      late final SubscriptionResult result;
      late final String sourceName;

      if (input.startsWith('{') || input.startsWith('[')) {
        result = Subscription.parse(input);
        sourceName = '粘贴的配置 JSON';
      } else if (_looksLikeSingleApi(input)) {
        final MaccmsSite? site = Subscription.siteFromApiUrl(input);
        if (site == null) throw const FormatException('接口地址无效');
        result = SubscriptionResult(
          sites: <MaccmsSite>[site],
          liveUrls: <String>[],
          siteCount: 1,
        );
        sourceName = site.name;
      } else {
        if (!input.toLowerCase().startsWith('http')) {
          throw const FormatException('地址需以 http(s) 开头，或直接粘贴配置 JSON');
        }
        final String raw = await _fetchWithFallback(input);
        result = Subscription.parse(raw);
        sourceName = input;
      }

      if (result.sites.isEmpty && result.liveUrls.isEmpty) {
        setState(() {
          _loading = false;
          _message = result.siteCount == 0
              ? '没有识别到 site/lives 字段，请确认是 tvbox 配置或 maccms 接口'
              : '找到 ${result.siteCount} 个源，但都是脚本爬虫源（type3），iOS 端无法直接运行；'
                  '请换用含 type0/1 标准采集接口的配置';
        });
        return;
      }

      await Subscription.apply(result, name: sourceName);
      if (!mounted) return;

      final String msg =
          '导入成功：${result.sites.length} 个点播源 · ${result.liveUrls.length} 个直播源'
          '${result.siteCount > result.sites.length ? '（跳过 ${result.siteCount - result.sites.length} 个脚本源）' : ''}';
      setState(() {
        _loading = false;
        _savedSites = Subscription.loadSites();
        _savedLiveUrls = Subscription.loadLiveUrls();
        _savedName = Subscription.getName();
        _message = msg;
      });
      AppEffects.instance.toast(msg);
      widget.onImported?.call(result.sites.isNotEmpty);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = '导入失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
            const PageHeading(
              title: '订阅',
              subtitle: '导入配置后，点播与直播页会自动刷新',
            ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: '配置地址 / 接口地址 / 配置 JSON',
                      hintText: 'https://.../jsm.json\n或 https://.../api.php/provide/vod',
                      prefixIcon: Icon(Icons.link, size: 20),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      AppSecondaryButton(
                        text: '填入 jsm.json 地址',
                        compact: true,
                        onPressed: () =>
                            _urlCtrl.text = _sampleConfigUrl,
                      ),
                      AppSecondaryButton(
                        text: '清空',
                        compact: true,
                        onPressed: () => _urlCtrl.clear(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '支持完整 tvbox 配置、配置 JSON 文本，或单个 maccms 采集接口。'
                    '只提取 type0/1 标准采集站与 M3U 直播源；脚本爬虫源会跳过。'
                    'App 不内置任何资源。',
                    style: TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
                  ),
                  const SizedBox(height: 14),
                  AppPrimaryButton(
                    text: _loading ? '导入中…' : '导入订阅',
                    icon: Icons.download,
                    onPressed: _loading ? null : _import,
                  ),
                ],
              ),
            ),
            if (_message != null) ...<Widget>[
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  _message!,
                  style: TextStyle(
                    fontSize: 13,
                    color: _message!.startsWith('导入成功')
                        ? AppTokens.statusGreen(context)
                        : AppTokens.secondary(context),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            SectionTitle(
              title: '当前订阅',
              trailing: _savedSites.isEmpty ? '未导入' : '${_savedSites.length} 源',
            ),
            const SizedBox(height: 8),
            if (_savedName.isEmpty)
              _hint()
            else
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _savedName,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.secondary(context),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '点播 ${_savedSites.length} 个 · 直播 ${_savedLiveUrls.length} 个',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTokens.primaryText(context),
                      ),
                    ),
                    if (_savedSites.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      for (final MaccmsSite site
                          in _savedSites.take(12).toList())
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            '${site.name} · ${site.isXml ? 'XML' : 'JSON'}',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTokens.secondary(context),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (_savedSites.length > 12)
                        Text(
                          '…… 还有 ${_savedSites.length - 12} 个',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTokens.secondary(context),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '提示：标准采集站多为第三方公开接口，稳定性与合法性由源提供方负责，可能随时失效。',
                style: TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hint() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          Icon(Icons.info_outline, size: 20, color: AppTokens.secondary(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '粘贴配置地址、接口地址或配置 JSON 并导入后，点播与直播页即可使用。',
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
          ),
        ],
      ),
    );
  }
}
