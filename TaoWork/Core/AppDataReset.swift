import Foundation

/// 一键清空的唯一实现：UI「清空全部数据」与小豆远端 `clear scope=all` 共用。
///
/// 背景（豆包 P0-2）：过去只删 UserDefaults 的 `tw.v3.` 前缀键，各单例的 @Published
/// 内存态仍留着旧数据；ReportView 在 `willResignActive` 会把内存值自动写回，导致
/// 「清空后数据复活」。这里把内存态与持久化键一起清，并复位外观与路由状态。
///
/// 明确保留：小豆端口 `xiaodou.port`（非 `tw.v3.` 前缀，属于服务配置而非业务数据）。
/// 注意：AppTheme 的外观键 `tw.v3.appearance.mode` 虽带前缀，但属于显示偏好，
/// 这里单独复位为跟随系统（.system）后再清键，避免残留旧值。
enum AppDataReset {
  /// 一键清空：全部业务数据 + 内存态 + 缓存，保留小豆端口配置。
  static func clearAll() {
    // 1. 工作模块（排班 / 报数 / 草稿 / 历史 / 模板 / 时薪 / 自定义类目 / 本人姓名）
    WorkStore.shared.resetAll()

    // 2. 观看历史与喜欢
    WatchHistory.shared.clear()
    FavoriteStore.shared.clear()

    // 3. TV 片源 / 直播源 / 当前源 / 收藏 / 搜索历史 / 缓存
    let tv = TVRepository.shared
    tv.saveSources([])
    tv.saveLiveURLs([])
    tv.resetActiveSources()
    tv.clearCache()
    // 3b. 清 TV 内存态（items / sites / 解析结果 / 分类 / 聚合缓存 / state），
    //     否则清空后旧片源仍在内存中"复活"。
    tv.resetForDataClear()
    // 海报/封面内存+磁盘缓存一并清掉，清空后旧海报不再复活。
    ImageCache.shared.clearCache()
    NotificationCenter.default.post(name: Notification.Name("tv.data.didClear"), object: nil)

    // 4. 外观复位为跟随系统（先复位内存态，避免 didSet 又写回旧值）
    AppTheme.shared.mode = .system
    AppTheme.shared.applyAppearance()

    // 5. 路由的临时 UI 状态（搜索词 / 详情请求 / mm 分段），不退出 TV 板块
    XiaoDouRouter.shared.resetTransientState()

    // 6. 最后统一删除所有 tw.v3. 前缀的持久化键（上面各单例已清内存态，
    //    这里兜底清掉搜索历史、收藏、外观偏好等零散键）。
    Store.shared.clearAll()
  }

  /// 仅清缓存：保留订阅源与所有业务数据。
  static func clearCache() {
    TVRepository.shared.clearCache()
    ImageCache.shared.clearCache()
  }
}
