import 'package:flutter/material.dart';

import '../../core/native_service.dart';
import '../../widgets/ui.dart';
import 'source_registry.dart';
import 'subscription.dart';
import 'tv_actions.dart';

/// 订阅源管理：添加 / 删除 / 批量删除 / 重新检测。
/// 每一条源在加入前都会实际请求检测，不可用的源直接提示并拒绝加入。
class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _messageOk = false;
  List<SubscriptionSource> _sources = SourceRegistry.load();
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    Subscription.revision.addListener(_onChanged);
  }

  @override
  void dispose() {
    Subscription.revision.removeListener(_onChanged);
    _inputCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      _sources = SourceRegistry.load();
      _selected.removeWhere((String id) =>
          !_sources.any((SubscriptionSource s) => s.id == id));
    });
  }

  List<String> get _lines => _inputCtrl.text
      .split(RegExp(r'\r?\n'))
      .map((String s) => s.trim())
      .where((String s) => s.isNotEmpty)
      .toList();

  void _show(String message, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageOk = ok;
      _sources = SourceRegistry.load();
    });
  }

  Future<void> _add() async {
    final List<String> lines = _lines;
    if (lines.isEmpty) {
      _show('请输入源地址，或粘贴配置 JSON / M3U', ok: false);
      return;
    }
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.addMany(lines);
    if (!mounted) return;
    setState(() => _busy = false);
    _showResult(r);
    if (r['ok'] == true) _inputCtrl.clear();
  }

  Future<void> _addRecommended() async {
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.addMany(
      recommendedSources.map((RecommendedSource s) => s.url).toList(),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _showResult(r);
  }

  void _showResult(Map<String, dynamic> r) {
    final Map<String, dynamic> data =
        (r['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final List<dynamic> results = data['results'] as List<dynamic>? ?? <dynamic>[];
    final StringBuffer detail = StringBuffer(r['message']?.toString() ?? '');
    for (final dynamic item in results) {
      if (item is! Map) continue;
      detail.writeln("\n${item['ok'] == true ? '✓' : '✗'} ${item['message']}");
    }
    _show(detail.toString(), ok: r['ok'] == true);
  }

  Future<void> _checkInput() async {
    final List<String> lines = _lines;
    if (lines.isEmpty) {
      _show('请先填写一个源地址', ok: false);
      return;
    }
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.check(lines.first);
    if (!mounted) return;
    setState(() => _busy = false);
    _show(r['message']?.toString() ?? '', ok: r['ok'] == true);
  }

  Future<void> _pickFile() async {
    final Map<String, dynamic>? picked = await NativeService.pickTextFile();
    if (picked == null || !mounted) return;
    final String name = (picked['name'] ?? '文件').toString();
    final String text = (picked['text'] ?? '').toString();
    if (text.trim().isEmpty) {
      _show('文件是空的：$name', ok: false);
      return;
    }
    setState(() => _inputCtrl.text = text);
    _show('已读取 $name，点「一键添加」会先检测再加入', ok: true);
  }

  Future<void> _retest(SubscriptionSource source) async {
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.retest(source.id);
    if (!mounted) return;
    setState(() => _busy = false);
    _show('${source.name}：${r['message']}', ok: r['ok'] == true);
  }

  Future<bool> _confirm(String title, String content) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AppDialogShell(
        title: title,
        content: Text(content),
        actions: <Widget>[
          AppSecondaryButton(
            text: '取消',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AppPrimaryButton(
            text: '确定',
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _delete(SubscriptionSource source) async {
    if (!await _confirm(
      '删除订阅源',
      '确定删除「${source.name}」吗？该源贡献的站点会一起移除。',
    )) {
      return;
    }
    final Map<String, dynamic> r = await TvActions.delete(source.id);
    _show(r['message']?.toString() ?? '', ok: r['ok'] == true);
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) {
      _show('请先勾选要删除的源', ok: false);
      return;
    }
    if (!await _confirm(
      '批量删除',
      '确定删除选中的 ${_selected.length} 条订阅源吗？',
    )) {
      return;
    }
    setState(() => _busy = true);
    final Map<String, dynamic> r =
        await TvActions.deleteMany(_selected.toList());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
    });
    _show(r['message']?.toString() ?? '', ok: r['ok'] == true);
  }

  Future<void> _clearAll() async {
    if (_sources.isEmpty) {
      _show('当前没有订阅源', ok: false);
      return;
    }
    if (!await _confirm(
      '清空订阅源',
      '确定清空全部 ${_sources.length} 条订阅源吗？此操作不可撤销。',
    )) {
      return;
    }
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.clearAll();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
    });
    _show(r['message']?.toString() ?? '', ok: r['ok'] == true);
  }

  Future<void> _deleteInvalid() async {
    setState(() => _busy = true);
    final Map<String, dynamic> r = await TvActions.deleteInvalid();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
    });
    _show(r['message']?.toString() ?? '', ok: r['ok'] == true);
  }

  @override
  Widget build(BuildContext context) {
    final Color background = AppTokens.isDark(context)
        ? AppTokens.darkBackground
        : AppTokens.lightBackground;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        elevation: 0,
        surfaceTintColor: background,
        title: const Text('订阅源'),
        iconTheme: IconThemeData(color: AppTokens.primaryText(context)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          AppTokens.bottomContentPadding(context),
        ),
        children: <Widget>[
          const PageHeading(
            title: '订阅源',
            subtitle: '检测通过的源才会加入，失效源直接提示并跳过',
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.auto_awesome_outlined,
                        size: 18, color: AppTokens.accent(context)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '内置主备源',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.primaryText(context),
                        ),
                      ),
                    ),
                    Text(
                      '${recommendedSources.length} 条',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.secondary(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '饭太硬官方 · 宝盒4K聚合 · 摸鱼影视 · 蓝色影视王二小 · 兔年影视仓4K · 猫TV cattv。'
                  '快速抽样检测，iOS 不支持的 jar/js 脚本源会自动跳过。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppTokens.secondary(context),
                  ),
                ),
                const SizedBox(height: 10),
                AppPrimaryButton(
                  text: _busy ? '检测中…' : '一键检测添加推荐源',
                  icon: Icons.playlist_add_check,
                  onPressed: _busy ? null : _addRecommended,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  controller: _inputCtrl,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: '源地址（支持多行一次添加）',
                    hintText: '每行一个配置地址 / maccms 接口 / M3U 地址，也可直接粘贴配置 JSON',
                    prefixIcon: Icon(Icons.link, size: 20),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    AppSecondaryButton(
                      text: '从文件导入',
                      icon: Icons.folder_open,
                      compact: true,
                      onPressed: _busy ? null : _pickFile,
                    ),
                    AppSecondaryButton(
                      text: '仅检测',
                      icon: Icons.fact_check_outlined,
                      compact: true,
                      onPressed: _busy ? null : _checkInput,
                    ),
                    AppSecondaryButton(
                      text: '清空输入',
                      compact: true,
                      onPressed: () => setState(() => _inputCtrl.clear()),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppPrimaryButton(
                  text: _busy ? '检测并添加中…' : '一键添加可用源',
                  icon: Icons.add,
                  onPressed: _busy ? null : _add,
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
                  color: _messageOk
                      ? AppTokens.statusGreen(context)
                      : AppTokens.secondary(context),
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          SectionTitle(
            title: '当前源',
            trailing: '${_sources.length} 条',
          ),
          const SizedBox(height: 8),
          if (_sources.isNotEmpty) ...<Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                AppSecondaryButton(
                  text: _selected.length == _sources.length ? '取消全选' : '全选',
                  compact: true,
                  onPressed: () {
                    setState(() {
                      if (_selected.length == _sources.length) {
                        _selected.clear();
                      } else {
                        _selected
                            .addAll(_sources.map((SubscriptionSource s) => s.id));
                      }
                    });
                  },
                ),
                AppSecondaryButton(
                  text: '删除选中 ${_selected.length}',
                  compact: true,
                  onPressed: _busy ? null : _deleteSelected,
                ),
                AppSecondaryButton(
                  text: '清理失效',
                  compact: true,
                  onPressed: _busy ? null : _deleteInvalid,
                ),
                AppSecondaryButton(
                  text: '清空全部',
                  compact: true,
                  onPressed: _busy ? null : _clearAll,
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_sources.isEmpty)
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Text(
                '还没有添加订阅源。粘贴地址或选择文件后点「一键添加可用源」。',
                style:
                    TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
              ),
            )
          else
            for (final SubscriptionSource source in _sources)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _sourceCard(source),
              ),
        ],
      ),
    );
  }

  Widget _sourceCard(SubscriptionSource source) {
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 44,
                height: 44,
                child: Checkbox(
                  value: _selected.contains(source.id),
                  onChanged: (bool? v) {
                    setState(() {
                      if (v == true) {
                        _selected.add(source.id);
                      } else {
                        _selected.remove(source.id);
                      }
                    });
                  },
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: source.lastOk
                      ? AppTokens.statusGreen(context)
                      : AppTokens.danger,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  source.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.primaryText(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${source.kind} · 点播 ${source.siteCount} · 直播 ${source.liveCount}',
            style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
          ),
          if (source.lastMessage.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              source.lastMessage,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: AppSecondaryButton(
                  text: '重新检测',
                  compact: true,
                  onPressed: _busy ? null : () => _retest(source),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppSecondaryButton(
                  text: '删除',
                  compact: true,
                  onPressed: _busy ? null : () => _delete(source),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
