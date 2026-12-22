import Foundation

/// iOS 播放能力识别（移植 V2 `playback_support.dart`）。
/// 系统 AVPlayer 稳定支持 HLS(.m3u8)/MP4/MOV/M4V 与音频；
/// FLV/MKV/AVI/RMVB/WebM/TS 等需要额外解码器，本 App 不支持，必须屏蔽，
/// 否则用户点了会一直缓冲或直接黑屏（"点击播放缓冲慢"的假象之一）。
enum PlaybackSupport {
  /// 无扩展名的地址按 HLS/MP4 直链处理——大量采集站用不带后缀的接口输出 m3u8，
  /// 直接屏蔽会误杀正常片源。
  private static let supported: Set<String> = [
    "m3u8", "mp4", "m4v", "mov", "mp3", "m4a", "aac"
  ]
  private static let unsupported: Set<String> = [
    "flv", "mkv", "avi", "rm", "rmvb", "wmv", "webm",
    "mpg", "mpeg", "vob", "m2ts", "ts", "3gp", "hevc", "h265"
  ]

  /// 从 URL 取扩展名（兼容带查询参数）。
  static func ext(_ raw: String) -> String {
    guard let u = URL(string: raw) else { return "" }
    let path = u.path.lowercased()
    guard let dot = path.lastIndex(of: "."), dot < path.endIndex else { return "" }
    return String(path[path.index(after: dot)...])
  }

  /// 该地址能否在本机播放。
  static func supports(_ raw: String) -> Bool {
    let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let u = URL(string: url),
          let scheme = u.scheme?.lowercased(),
          scheme == "http" || scheme == "https" || scheme == "file" else { return false }
    let e = ext(url)
    if e.isEmpty { return true }               // 无后缀按直链处理
    if supported.contains(e) { return true }
    return false
  }

  /// 用户能看懂的屏蔽原因。
  static func reason(_ raw: String) -> String {
    let e = ext(raw)
    if e.isEmpty { return "地址无效" }
    if unsupported.contains(e) { return "当前 iPhone 不支持 \(e) 格式，请换一条线路" }
    return "当前 iPhone 不支持 \(e) 格式"
  }
}
