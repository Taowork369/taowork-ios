import 'package:flutter/material.dart';

import '../theme/media_tokens.dart';

/// 分区标题 + 可选的「更多」动作。
class MediaSectionTitle extends StatelessWidget {
  const MediaSectionTitle({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MediaTokens.pageMargin,
        vertical: MediaTokens.s2,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: MediaTokens.sectionSize,
                fontWeight: FontWeight.w500,
                color: MediaTokens.text(context),
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            Semantics(
              button: true,
              label: actionLabel!,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MediaTokens.s1,
                    vertical: MediaTokens.s2,
                  ),
                  child: Text(
                    actionLabel!,
                    style: TextStyle(
                      fontSize: MediaTokens.captionSize,
                      color: MediaTokens.accent(context),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
