import 'package:flutter/painting.dart';

import '../features/tv/subscription.dart';
import '../features/tv/tv_actions.dart';
import 'app_state.dart';
import 'storage.dart';
import 'theme.dart';

/// 缓存与数据清理的统一入口：界面按钮与小豆远程调用共用。
class AppCache {
  /// 只清缓存：图片内存缓存、站点响应缓存、源检测缓存、JSON 索引缓存。
  /// 不删除任何用户数据，清完页面会自行重新拉取。
  static Map<String, dynamic> clearCache() {
    Storage.clearMemoryCache();
    TvActions.clearRuntimeCache();
    imageCache.clear();
    imageCache.clearLiveImages();
    return <String, dynamic>{
      'ok': true,
      'message': '已清除缓存数据，本机记录完整保留',
      'data': <String, dynamic>{
        'images': true,
        'siteResponses': true,
        'sourceChecks': true,
      },
    };
  }

  /// 一键清空全部软件数据：报数草稿/历史、排班、设置、订阅源、收藏与播放进度。
  /// 控制令牌保留，避免清空后小豆失联。
  static Future<Map<String, dynamic>> clearAll({
    AppState? appState,
    ThemeController? theme,
  }) async {
    clearCache();
    final int removed = await Storage.clearAll();
    await appState?.load();
    await theme?.load();
    Subscription.revision.value++;
    return <String, dynamic>{
      'ok': true,
      'message': '已清空全部软件数据（$removed 项），控制令牌已保留',
      'data': <String, dynamic>{
        'removedKeys': removed,
        'controlTokenKept': true,
      },
    };
  }
}
