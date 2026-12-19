import 'package:flutter/material.dart';

import '../core/storage.dart';
import 'ui.dart';

/// 经营趋势卡片（惊喜功能）：从本地报数历史里提取最近几次的关键指标，
/// 画成迷你柱状图并标出环比涨跌。完全基于已有历史数据，不联网、不新增依赖、
/// 不改动任何现有页面逻辑。指标切换复用 AppSegmented，支持像原生分段控件一样
/// 按住跟手拖动。涨用红、跌用绿（国内读盘习惯）。
class TrendCard extends StatefulWidget {
  const TrendCard({super.key});

  @override
  State<TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<TrendCard> {
  /// 显示名与历史 values 里的 key 一一对应。
  static const List<String> _labels = <String>['Sales', 'ADT', 'AT', 'food'];
  static const List<String> _keys = <String>[
    'sales',
    'adt',
    'at',
    'foodStore',
  ];

  int _selected = 0;

  /// 取最近 count 条历史里该指标的有效数值，按时间从旧到新排列。
  /// 历史是 insert(0) 存储（index 0 最新），所以取前 count 条后反转。
  List<double> _series(String key, {int count = 7}) {
    final history = Storage.getJsonList(StorageKeys.reportHistory);
    final values = <double>[];
    for (final entry in history.take(count)) {
      final raw = entry['values'];
      if (raw is! Map) continue;
      final text = raw[key]?.toString().trim() ?? '';
      if (text.isEmpty) continue;
      final parsed = double.tryParse(text);
      if (parsed == null || parsed <= 0) continue;
      values.add(parsed);
    }
    return values.reversed.toList();
  }

  static String _fmt(double value) {
    if (value >= 10000) return '${(value / 10000).toStringAsFixed(1)}w';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    return value.toStringAsFixed(value % 1 == 0 ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final series = _series(_keys[_selected]);
    final secondary = AppTokens.secondary(context);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.show_chart,
                size: 17,
                color: AppTokens.accentInk(context),
              ),
              const SizedBox(width: 8),
              Text(
                '经营趋势',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.primaryText(context),
                ),
              ),
              const Spacer(),
              if (series.length >= 2) _deltaBadge(series),
            ],
          ),
          const SizedBox(height: 12),
          AppSegmented<String>(
            values: _keys,
            labels: _labels,
            groupValue: _keys[_selected],
            onChanged: (String value) {
              final index = _keys.indexOf(value);
              if (index >= 0) setState(() => _selected = index);
            },
          ),
          const SizedBox(height: 16),
          if (series.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                '存 2 次以上历史后，这里会画出 ${_labels[_selected]} 走势',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: secondary),
              ),
            )
          else
            _bars(series, secondary),
        ],
      ),
    );
  }

  /// 环比徽标：最新一次相对上一次的涨跌，涨红跌绿。
  Widget _deltaBadge(List<double> series) {
    final last = series.last;
    final prev = series[series.length - 2];
    final percent = (last - prev) / prev * 100;
    final rising = percent >= 0;
    final color = rising
        ? AppTokens.dangerInk(context)
        : AppTokens.statusGreen(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTokens.softFill(context),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${rising ? '▲' : '▼'} ${percent.abs().toStringAsFixed(1)}%',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// 迷你柱状图：底部对齐，最新一根用强调色，其余用浅色。
  Widget _bars(List<double> series, Color secondary) {
    final max = series.reduce((a, b) => a > b ? a : b);
    final accent = AppTokens.accentInk(context);
    final soft = AppTokens.accentSoft(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 96,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < series.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        _fmt(series[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: i == series.length - 1 ? accent : secondary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        height: (series[i] / max * 62)
                            .clamp(6.0, 62.0)
                            .toDouble(),
                        decoration: BoxDecoration(
                          color: i == series.length - 1 ? accent : soft,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${series.length} 次记录 · 最新 ${_fmt(series.last)}',
          style: TextStyle(fontSize: 11, color: secondary),
        ),
      ],
    );
  }
}
