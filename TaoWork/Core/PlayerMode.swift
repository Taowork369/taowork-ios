import Foundation

/// 视频播放器切换选项（对齐 MarcoMovie 的播放器偏好入口）。
/// - cinema：内置影院播放器（自绘 HUD：选集 / 线路 / 倍速 / 进度），系统原生控件关闭。
/// - system：系统原生播放器（AVPlayerViewController 控件，含音轨 / 字幕 / 画中画）。
/// 同一时刻只会加载其中一种控制层，绝不出现两套 UI 叠加。
enum PlayerMode: String, CaseIterable, Identifiable, Equatable {
  case cinema = "cinema"
  case system = "system"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .cinema: return "内置影院"
    case .system: return "系统播放器"
    }
  }

  var symbol: String {
    switch self {
    case .cinema: return "rectangle.on.rectangle"
    case .system: return "play.rectangle"
    }
  }

  var note: String {
    switch self {
    case .cinema: return "选集 / 线路 / 倍速 / 进度全在画面内"
    case .system: return "系统原生控件，支持音轨与字幕"
    }
  }

  static var current: PlayerMode {
    get {
      let raw = Store.shared.string("player.mode") ?? ""
      return PlayerMode(rawValue: raw) ?? .cinema
    }
    set { Store.shared.setString(newValue.rawValue, "player.mode") }
  }
}
