import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'maccms.dart';
import 'subscription.dart';

/// 订阅导入页：粘贴 tvbox 配置地址 → 下载 → 提取标准采集站 + 直播源 → 保存。
class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  final TextEditingController _urlCtrl = TextEditingController();
  bool _loading = false;
  String? _message;
  final List<MaccmsSite> _savedSites = Subscription.loadSites();
  final List<String> _savedLiveUrls = Subscription.loadLiveUrls();
  final String _savedName = Subscription.getName();

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    String url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _message = '请输入订阅地址');
      return;
    }
    if (!url.startsWith('http')) {
      setState(() => _message = '地址需以 http(s) 开头');
      return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final String raw = await Maccms.fetchText(url);
      final SubscriptionResult result = Subscription.parse(raw);
      if (!mounted) return;
      if (result.sites.isEmpty && result.liveUrls.isEmpty) {
        setState(() {
          _loading = false;
          _message = '未找到可用的标准采集站或直播源（该配置可能全是脚本爬虫源）';
        });
        return;
      }
      await Subscription.apply(result, name: url);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _savedSites.clear();
        _savedSites.addAll(result.sites);
        _savedLiveUrls.clear();
        _savedLiveUrls.addAll(result.liveUrls);
        _message = '导入成功：${result.sites.length} 个点播源 · ${result.liveUrls.length} 个直播源'
            '（跳过 ${result.siteCount - result.sites.length} 个不支持的脚本源）';
      });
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
              subtitle: '导入配置，自动提取标准采集站与直播源',
            ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: '订阅地址',
                      hintText: 'https://.../jsm.json',
                      prefixIcon: Icon(Icons.link, size: 20),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '只提取标准采集站（HTTP/JSON/XML）与直播 M3U；脚本爬虫源会跳过。'
                    'App 不内置任何资源，请自行导入你有权限访问的配置。',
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
                child: Text(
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
            SectionTitle(title: '当前订阅', trailing: _savedSites.isEmpty ? '未导入' : '${_savedSites.length} 源'),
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
                      style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '点播 ${_savedSites.length} 个 · 直播 ${_savedLiveUrls.length} 个',
                      style: TextStyle(fontSize: 13, color: AppTokens.primaryText(context)),
                    ),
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
              '粘贴配置地址并导入后，点播与直播页即可使用。',
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
          ),
        ],
      ),
    );
  }
}
