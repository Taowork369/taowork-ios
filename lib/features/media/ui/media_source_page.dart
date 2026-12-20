import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';

/// 源管理页：导入（单行/批量）、选择当前源、测试连通、删除。
class MediaSourcePage extends StatefulWidget {
  const MediaSourcePage({super.key});

  @override
  State<MediaSourcePage> createState() => _MediaSourcePageState();
}

class _MediaSourcePageState extends State<MediaSourcePage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _api = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _api.dispose();
    super.dispose();
  }

  Future<void> _add(BuildContext context) async {
    final String api = _api.text.trim();
    if (api.isEmpty) return;
    final String name = _name.text.trim().isEmpty ? '采集站' : _name.text.trim();
    await context.read<MediaState>().addSource(
          MediaSource(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: name,
            api: api,
          ),
        );
    _name.clear();
    _api.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('片源已添加')),
    );
  }

  Future<void> _batchImport(BuildContext context) async {
    final TextEditingController bulk = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('批量导入'),
        content: TextField(
          controller: bulk,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: '每行一个 MacCms API 地址',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final List<MediaSource> list = bulk.text
        .split(RegExp(r'\r?\n'))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .map((String s) => MediaSource(
              id: DateTime.now().microsecondsSinceEpoch.toString() + s.hashCode.toString(),
              name: '采集站',
              api: s,
            ))
        .toList();
    await context.read<MediaState>().addSources(list);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已导入 ${list.length} 个片源')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<MediaState>(
      builder: (BuildContext context, MediaState state, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('片源管理'),
            actions: <Widget>[
              Semantics(
                button: true,
                label: '批量导入',
                child: GestureDetector(
                  onTap: () => _batchImport(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: MediaTokens.s4),
                    child: Icon(Icons.playlist_add),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(MediaTokens.pageMargin),
            children: <Widget>[
              TextField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: '名称（可选）',
                  filled: true,
                  fillColor: MediaTokens.surface(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: MediaTokens.s3),
              TextField(
                controller: _api,
                decoration: InputDecoration(
                  labelText: 'MacCms API 地址',
                  hintText: 'http://example.com/api.php/api/v3',
                  filled: true,
                  fillColor: MediaTokens.surface(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: MediaTokens.s3),
              Semantics(
                button: true,
                label: '添加片源',
                child: GestureDetector(
                  onTap: () => _add(context),
                  child: Container(
                    constraints:
                        const BoxConstraints(minHeight: MediaTokens.minHit),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: MediaTokens.accent(context),
                      borderRadius:
                          BorderRadius.circular(MediaTokens.radiusControl),
                    ),
                    child: const Text(
                      '添加片源',
                      style: TextStyle(
                        fontSize: MediaTokens.bodySize,
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: MediaTokens.s6),
              MediaSectionLabel(text: '已导入 ${state.sources.length} 个片源'),
              const SizedBox(height: MediaTokens.s2),
              ...state.sources.map((MediaSource s) {
                final bool active = s.id == state.activeSourceId;
                return Semantics(
                  button: true,
                  selected: active,
                  label: s.name,
                  child: GestureDetector(
                    onTap: () => state.setActiveSource(s.id),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: MediaTokens.s2),
                      padding: const EdgeInsets.all(MediaTokens.s4),
                      decoration: BoxDecoration(
                        color: MediaTokens.surface(context),
                        borderRadius: BorderRadius.circular(
                          MediaTokens.radiusCard,
                        ),
                        border: active
                            ? Border.all(color: MediaTokens.accent(context))
                            : null,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            active ? Icons.check_circle : Icons.circle_outlined,
                            color: active
                                ? MediaTokens.accent(context)
                                : MediaTokens.secondaryText(context),
                          ),
                          const SizedBox(width: MediaTokens.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  s.name,
                                  style: TextStyle(
                                    fontSize: MediaTokens.bodySize,
                                    color: MediaTokens.text(context),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: MediaTokens.s1),
                                Text(
                                  s.api,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: MediaTokens.microSize,
                                    color: MediaTokens.secondaryText(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: '测试连通',
                            child: GestureDetector(
                              onTap: () async {
                                final bool ok = await state.testSource(s.id);
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(ok ? '连接正常' : '连接失败'),
                                  ),
                                );
                              },
                              child: const Padding(
                                padding: EdgeInsets.all(MediaTokens.s2),
                                child: Icon(Icons.wifi),
                              ),
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: '删除片源',
                            child: GestureDetector(
                              onTap: () => state.deleteSource(s.id),
                              child: const Padding(
                                padding: EdgeInsets.all(MediaTokens.s2),
                                child: Icon(Icons.delete_outline),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 96),
            ],
          ),
        );
      },
    );
  }
}

class MediaSectionLabel extends StatelessWidget {
  const MediaSectionLabel({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: MediaTokens.sectionSize,
        fontWeight: FontWeight.w500,
        color: MediaTokens.text(context),
      ),
    );
  }
}
