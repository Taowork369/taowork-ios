import 'package:flutter/material.dart';

import '../theme/media_tokens.dart';

/// 分段控件（线路/分类切换）。选中胶囊带滑动动效，最小热区 44pt。
class MediaSegmentedBar extends StatelessWidget {
  const MediaSegmentedBar({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaTokens.minHit,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: MediaTokens.pageMargin),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: MediaTokens.s2),
        itemBuilder: (BuildContext context, int i) {
          final bool active = i == selected;
          return Semantics(
            button: true,
            selected: active,
            label: labels[i],
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: MediaTokens.transition,
                constraints: const BoxConstraints(minHeight: MediaTokens.minHit),
                padding: const EdgeInsets.symmetric(horizontal: MediaTokens.s4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active
                      ? MediaTokens.accent(context)
                      : MediaTokens.surface(context),
                  borderRadius: BorderRadius.circular(MediaTokens.radiusControl),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: MediaTokens.captionSize,
                    fontWeight: FontWeight.w500,
                    color: active
                        ? Colors.white
                        : MediaTokens.secondaryText(context),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
