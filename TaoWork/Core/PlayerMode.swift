import Foundation
import AVFoundation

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

/// 画面显示面积 / 填充方式（解决「竖版或异形比例视频经常无法填满」）。
/// 默认「铺满」；用户可随时切到「完整适配」或「拉伸铺满」。
enum PlayerVideoGravity: String, CaseIterable, Identifiable {
  case fill = "fill"
  case fit = "fit"
  case stretch = "stretch"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .fill: return "铺满（裁切边缘）"
    case .fit: return "完整适配（留黑边）"
    case .stretch: return "拉伸铺满"
    }
  }

  var shortTitle: String {
    switch self {
    case .fill: return "铺满"
    case .fit: return "适配"
    case .stretch: return "拉伸"
    }
  }

  var symbol: String {
    switch self {
    case .fill: return "square.fill"
    case .fit: return "square"
    case .stretch: return "rectangle"
    }
  }

  var layerValue: AVLayerVideoGravity {
    switch self {
    case .fill: return .resizeAspectFill
    case .fit: return .resizeAspect
    case .stretch: return .resize
    }
  }

  static var current: PlayerVideoGravity {
    get { PlayerVideoGravity(rawValue: Store.shared.string("player.videoGravity") ?? "") ?? .fill }
    set { Store.shared.setString(newValue.rawValue, "player.videoGravity") }
  }
}
