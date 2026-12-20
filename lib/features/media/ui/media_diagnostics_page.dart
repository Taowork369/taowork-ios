import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/control_server.dart';
import '../../../core/relay_client.dart';
import '../media_state.dart';
import '../theme/media_tokens.dart';

/// 极简诊断浮层：中继在线 / 最近一条 Agent 指令 / 迁移状态。
/// 不显示明文令牌。
class MediaDiagnosticsPage extends StatelessWidget {
  const MediaDiagnosticsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final MediaState media = context.watch<MediaState>();
    final RelayClient relay = context.watch<RelayClient>();
    final ControlServer control = ControlServer.instance;
    final Map<String, dynamic>? last = control.lastAgentAction;

    return Scaffold(
      appBar: AppBar(title: const Text('诊断')),
      body: ListView(
        padding: const EdgeInsets.all(MediaTokens.pageMargin),
        children: <Widget>[
          _card(
            context,
            title: '媒体迁移',
            rows: <Widget>[
              _row(context, '状态', media.migrationDone ? '已完成' : '进行中/失败'),
              _row(context, '错误', media.migrationError ?? '无'),
              _row(context, '片源数', '${media.sources.length}'),
              _row(context, '当前源', media.activeSourceId.isEmpty ? '未选择' : media.activeSourceId),
            ],
          ),
          _card(
            context,
            title: '连接',
            rows: <Widget>[
              _row(context, '公网中继', relay.state.name),
              _row(context, '本地服务', control.isRunning ? '运行中 :${control.port}' : '未运行'),
            ],
          ),
          _card(
            context,
            title: '最近一条 Agent 指令',
            rows: <Widget>[
              _row(context, '时间', last?['time']?.toString() ?? '暂无'),
              _row(context, '动作', last?['path']?.toString() ?? '—'),
              _row(context, '来源', last?['source']?.toString() ?? '—'),
              _row(context, '幂等键', last?['key']?.toString().isEmpty ?? true
                  ? '无'
                  : last!['key'].toString()),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(MediaTokens.s4),
            child: Text(
              '仅展示状态与动作，不显示鉴权令牌。',
              style: TextStyle(
                fontSize: MediaTokens.microSize,
                color: MediaTokens.secondaryText(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required List<Widget> rows,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: MediaTokens.s4),
      padding: const EdgeInsets.all(MediaTokens.s4),
      decoration: BoxDecoration(
        color: MediaTokens.surface(context),
        borderRadius: BorderRadius.circular(MediaTokens.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: MediaTokens.sectionSize,
              fontWeight: FontWeight.w500,
              color: MediaTokens.text(context),
            ),
          ),
          const SizedBox(height: MediaTokens.s3),
          ...rows,
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: MediaTokens.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: TextStyle(
                fontSize: MediaTokens.captionSize,
                color: MediaTokens.secondaryText(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: MediaTokens.captionSize,
                color: MediaTokens.text(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
