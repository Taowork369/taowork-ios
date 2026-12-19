import 'package:flutter/material.dart';

import '../../features/report/report_page.dart';
import '../../features/schedule/schedule_page.dart';
import '../../widgets/ui.dart';

/// 「工作」页：把原来的报数页与排班·工时页合并到一个 tab。
/// 顶部是借鉴 Marco Movie 灵动丸的玻璃胶囊分段键，下面用 IndexedStack 承载
/// 两个原有页面——内部功能一行不改，切换时各自的滚动位置与输入状态都保留。
class WorkPage extends StatefulWidget {
  const WorkPage({super.key, required this.sectionNotifier});

  /// 由外层（小豆远程导航）驱动的分段索引：0 报数 / 1 排班。
  final ValueNotifier<int> sectionNotifier;

  @override
  State<WorkPage> createState() => _WorkPageState();
}

class _WorkPageState extends State<WorkPage> {
  int _section = 0;

  @override
  void initState() {
    super.initState();
    final value = widget.sectionNotifier.value;
    _section = (value == 0 || value == 1) ? value : 0;
    widget.sectionNotifier.addListener(_onRemoteSection);
  }

  void _onRemoteSection() {
    final value = widget.sectionNotifier.value;
    if ((value == 0 || value == 1) && value != _section) {
      setState(() => _section = value);
    }
  }

  @override
  void dispose() {
    widget.sectionNotifier.removeListener(_onRemoteSection);
    super.dispose();
  }

  void _select(int index) {
    if (index == _section) return;
    setState(() => _section = index);
    // 同步回 notifier，避免外层再次监听时把分段拉回旧值。
    widget.sectionNotifier.value = index;
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final double topInset = mq.viewPadding.top;
    // 灵动丸分段键占用的额外顶部空间：胶囊 44pt + 上下间距。
    const double sectionPad = 58;

    return Stack(
      children: <Widget>[
        // 抬高子页面的顶部安全区，让内容从胶囊下方开始，避免遮挡概览卡片。
        // 只改 viewPadding.top，不动 viewInsets（键盘）与底部安全区。
        Positioned.fill(
          child: MediaQuery(
            data: mq.copyWith(
              viewPadding: mq.viewPadding.copyWith(top: topInset + sectionPad),
            ),
            child: IndexedStack(
              index: _section,
              children: const <Widget>[
                ReportPage(),
                SchedulePage(),
              ],
            ),
          ),
        ),
        Positioned(
          top: topInset + 68,
          left: 16,
          right: 16,
          child: _PillSegment(index: _section, onChanged: _select),
        ),
      ],
    );
  }
}

/// 灵动丸玻璃胶囊分段键：白/深灰高亮滑块 + 弹簧归位，借鉴 Marco Movie 的
/// Dynamic Pill 交互，但保持零依赖、零原生代码。
class _PillSegment extends StatelessWidget {
  const _PillSegment({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final bool isDark = AppTokens.isDark(context);
    final Color accent = AppTokens.accent(context);
    final Color secondary = AppTokens.secondary(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double itemWidth = (constraints.maxWidth - 6) / 2;
        return Container(
          height: 44,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AppTokens.glassFill(context, opacity: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppTokens.glassBorder(context), width: 0.5),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.30 : 0.10),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            children: <Widget>[
              AnimatedPositioned(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutBack,
                left: 3 + itemWidth * index,
                top: 3,
                bottom: 3,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF545458) : Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withOpacity(isDark ? 0.32 : 0.12),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              _item(0, itemWidth, Icons.assignment_outlined, '报数', index == 0, accent, secondary),
              _item(1, itemWidth, Icons.calendar_month_outlined, '排班', index == 1, accent, secondary),
            ],
          ),
        );
      },
    );
  }

  Widget _item(
    int i,
    double width,
    IconData icon,
    String label,
    bool selected,
    Color accent,
    Color secondary,
  ) {
    return Positioned(
      left: 3 + width * i,
      top: 3,
      bottom: 3,
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(i),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: selected ? accent : secondary),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? accent : secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
