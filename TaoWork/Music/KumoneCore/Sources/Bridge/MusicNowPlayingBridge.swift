import Combine
import Foundation

/// 宿主首页可消费的只读播放快照。
/// 值类型隔离 KumoneCore 的内部模型，宿主无需 import 内部 Track/PlayerService。
public struct MusicNowPlayingInfo: Equatable {
  public let title: String
  public let artist: String
  public let album: String
  public let artworkURL: String
  public let isPlaying: Bool
  public let duration: TimeInterval

  public init(title: String, artist: String, album: String,
              artworkURL: String, isPlaying: Bool, duration: TimeInterval) {
    self.title = title
    self.artist = artist
    self.album = album
    self.artworkURL = artworkURL
    self.isPlaying = isPlaying
    self.duration = duration
  }
}

/// 把 kumone 播放器的当前曲目/播放状态桥接给宿主 SwiftUI。
/// 只在主线程发布，切歌或暂停时自动刷新首页 Music 卡片。
public final class MusicNowPlayingBridge: ObservableObject {
  public static let shared = MusicNowPlayingBridge()

  @Published public private(set) var current: MusicNowPlayingInfo?

  private var cancellables = Set<AnyCancellable>()

  private init() {
    // PlayerService 为 @MainActor，延迟到主线程订阅，避免在后台线程触控主演员状态。
    DispatchQueue.main.async { [weak self] @MainActor in
      guard let self else { return }
      let player = PlayerService.shared
      player.$currentTrack
        .combineLatest(player.$isPlaying)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] track, isPlaying in
          self?.apply(track: track, isPlaying: isPlaying)
        }
        .store(in: &self.cancellables)
    }
  }

  private func apply(track: Track?, isPlaying: Bool) {
    guard let track else {
      current = nil
      return
    }
    let info = MusicNowPlayingInfo(
      title: track.name,
      artist: track.artistNames,
      album: track.album.name,
      artworkURL: track.album.picUrl ?? "",
      isPlaying: isPlaying,
      duration: track.duration
    )
    guard current != info else { return }
    current = info
  }
}
