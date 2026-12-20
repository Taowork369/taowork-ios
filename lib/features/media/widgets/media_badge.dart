import 'package:flutter/material.dart';

import '../theme/media_tokens.dart';

/// 备注/年份/集数角标。玻璃功能层不用实色，这里用低透明填充即可。
class MediaBadge extends StatelessWidget {
  const MediaBadge({
    super.key,
    required this.text,
    this.compact = false,
    this.outlined = false,
  });

  final String text;
  final bool compact;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? MediaTokens.s1 : MediaTokens.s2,
        vertical: compact ? 2 : MediaTokens.s1,
      ),
      decoration: BoxDecoration(
        color: outlined
            ? Colors.black.withValues(alpha: 0.34)
            : MediaTokens.accent(context).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(MediaTokens.radiusSmall),
        border: outlined
            ? Border.all(color: Colors.white.withValues(alpha: 0.28))
            : null,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? MediaTokens.microSize : MediaTokens.captionSize,
          color: outlined ? Colors.white : MediaTokens.accent(context),
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
