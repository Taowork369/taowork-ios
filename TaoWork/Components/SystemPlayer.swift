import SwiftUI
import AVKit

/// 播放器共享状态：系统播放器与自定义 HUD 之间的唯一通道。
/// 保留 AVPlayerViewController 的全部原生控件（系统自带音轨/字幕/画中画），
/// HUD 只补充线路、选集、倍速与错误恢复，不重造播放器。
final class PlayerController: ObservableObject {
  @Published var rate: Float = 1
  @Published var isPlaying: Bool = true
  @Published var progress: Double = 0
  @Published var duration: Double = 0
  @Published var errorMessage: String?

  weak var player: AVPlayer?
  /// 暂停 / 关闭 / 换集时补写一次进度（平时 5s 节流写一次）。
  var flushProgress: (() -> Void)?
  /// 由播放器注入：实时切换 AVPlayerLayer.videoGravity（铺满 / 适配 / 拉伸）。
  var applyVideoGravity: ((AVLayerVideoGravity) -> Void)?

  func applyRate(_ value: Float) {
    rate = value
    guard let player else { return }
    // defaultRate 是 iOS 16+ API；iOS 15 直接设置 rate。
    // 关键：不用 playImmediately(atRate:)。该 API 会跳过已有缓冲立即起播，
    // 缓冲不足时被迫重新拉流，正是「恢复播放 / 长按倍速后偶发卡一下」的来源。
    if #available(iOS 16.0, *) { player.defaultRate = value }
    if isPlaying { player.rate = value }
  }

  func togglePlay() {
    isPlaying.toggle()
    guard let player else { return }
    if isPlaying {
      if #available(iOS 16.0, *) { player.defaultRate = rate }
      player.rate = rate
    } else {
      player.pause()
      flushProgress?()
    }
  }

  func seek(to seconds: Double) {
    guard seconds.isFinite, seconds >= 0 else { return }
    // ±0.5s 容差让 AVPlayer 落到最近可解码位置，避免精确 seek 等待关键帧造成卡顿。
    let target = CMTime(seconds: seconds, preferredTimescale: 600)
    let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
    player?.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance)
  }

  func clearError() { errorMessage = nil }
}

/// 直接调用 iOS 系统播放器（AVPlayerViewController）。
/// 遵循 Apple HIG「Playing video / Going full screen」：系统原生控件、原生横屏、
/// 画中画与隔空播放全部免费获得，无需自绘 HUD。
///
/// 本轮修复（用户硬要求）：
/// - 横屏资源退出后整个 App 停在横屏 → 由 OrientationManager 统一裁决，退出即恢复竖屏。
/// - 拖拽退出不管用 → 下拉手势优先走 onClose 回调（SwiftUI 层清空播放状态），
///   避免 UIKit dismiss 与 SwiftUI binding 状态不一致导致「关不掉 / 再点没反应」。
/// - 横屏资源自动横屏、竖屏资源不转。
struct SystemPlayer: UIViewControllerRepresentable {
  let url: URL
  let title: String?
  let onClose: (() -> Void)?
  var autoLandscape: Bool = true
  var enablePiP: Bool = true
  /// 自定义 HUD 与播放器共享状态；不传则纯系统播放器。
  var controller: PlayerController?
  var onProgress: ((Double, Double) -> Void)?
  /// 播放失败回调：写入失败记忆，供「坏线路降权」使用（避免下次又点到坏地址）。
  var onFailure: (() -> Void)?
  /// 播放成功起播回调：清除该 URL 的失败记忆（源恢复了）。
  var onPlaying: (() -> Void)?
  /// 详情播放器由自绘 HUD 独占控制层时传 false；直播页不传，保持系统原生控件。
  var showsNativeControls: Bool = true
  /// 播放身份：同一 URL 的「重试」也要重建 AVPlayerItem，不能只靠 URL 比较。
  var sourceID: String? = nil
  /// 前向预缓冲秒数：0 = 交给系统按网络与码率自动选择（点播默认）。
  /// 旧版写死 2 秒，网络稍有抖动就耗尽缓冲，是「播放中偶尔明显卡顿」的主因；
  /// 直播页可显式传较小值（如 6s）兼顾低延迟与抗抖动。
  var preferredForwardBufferDuration: TimeInterval = 0
  /// 画面显示面积：默认铺满（解决异形比例视频留黑边），可由 HUD 实时切换。
  var videoGravity: AVLayerVideoGravity = PlayerVideoGravity.current.layerValue

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let vc = AVPlayerViewController()
    context.coordinator.configure(
      vc,
      url: url,
      title: title,
      enablePiP: enablePiP,
      showsNativeControls: showsNativeControls,
      preferredForwardBufferDuration: preferredForwardBufferDuration,
      controller: controller,
      onProgress: onProgress,
      onFailure: onFailure,
      onPlaying: onPlaying,
      videoGravity: videoGravity,
      sourceID: sourceID,
      attachPan: showsNativeControls
    )
    return vc
  }

  /// 真正的换源：同一 AVPlayer 上 replaceCurrentItem，不重建整个播放器。
  /// 这样换集 / 换线路 / 重试不会因 fullScreenCover 重建而闪退或"点了没反应"。
  func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
    context.coordinator.replaceItemIfNeeded(
      in: vc,
      url: url,
      sourceID: sourceID,
      preferredForwardBufferDuration: preferredForwardBufferDuration,
      controller: controller,
      onProgress: onProgress,
      onFailure: onFailure,
      onPlaying: onPlaying,
      videoGravity: videoGravity
    )
  }

  static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
    // 关闭只由 X 按钮 / 下拉手势触发；这里若再回调 onClose 会把 SwiftUI 的 playURL 清空，
    // 导致换集重建时旧实例 dismantle 直接把新播放器关掉。
    coordinator.flushProgress()
    vc.player?.pause()
    coordinator.sizeObservation = nil
    coordinator.statusObservation = nil
    coordinator.clearStallObservers()
    if let observer = coordinator.timeObserver {
      vc.player?.removeTimeObserver(observer)
      coordinator.timeObserver = nil
    }
    coordinator.controller?.player = nil
    coordinator.controller?.flushProgress = nil
    coordinator.controller?.applyVideoGravity = nil
    // 退出播放器必须恢复竖屏（关键修复）。
    OrientationManager.shared.lockPortrait()
    BackgroundKeeper.shared.resumeAfterVideo()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(onClose: onClose, autoLandscape: autoLandscape)
  }

  // MARK: - Coordinator：横屏探测 + 拖拽返回 + 进度/错误

  final class Coordinator: NSObject, UIGestureRecognizerDelegate, UIAdaptivePresentationControllerDelegate {
    weak var owner: AVPlayerViewController?
    let onClose: (() -> Void)?
    /// 原生 modal 被系统「完成」按钮或下拉 dismiss 时回调，用于清空 SwiftUI binding。
    var onDismiss: (() -> Void)?
    var autoLandscape: Bool
    weak var controller: PlayerController?
    var onProgress: ((Double, Double) -> Void)?
    var onFailure: (() -> Void)?
    var onPlaying: (() -> Void)?
    /// 本次播放是否已回报过起播成功，避免重复清记录。
    /// updateUIViewController 换源时需要重置，故不能是 private。
    var didReportPlaying = false
    var currentURL: URL?
    var currentSourceID: String?
    private var lastProgressWrite = Date()
    var sizeObservation: NSKeyValueObservation?
    var statusObservation: NSKeyValueObservation?
    var timeObserver: Any?
    private var stallObservers: [NSObjectProtocol] = []
    private var stallTimes: [Date] = []
    var currentGravity: AVLayerVideoGravity = PlayerVideoGravity.current.layerValue
    fileprivate var didRequestLandscape = false
    private var startY: CGFloat = 0
    private var startX: CGFloat = 0

    init(onClose: (() -> Void)?, autoLandscape: Bool) {
      self.onClose = onClose
      self.autoLandscape = autoLandscape
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
      onDismiss?()
    }

    /// 系统播放器统一装配：SwiftUI 嵌入与 UIKit 原生 modal present 共用同一套观测逻辑。
    func configure(
      _ vc: AVPlayerViewController,
      url: URL,
      title: String?,
      enablePiP: Bool,
      showsNativeControls: Bool,
      preferredForwardBufferDuration: TimeInterval,
      controller: PlayerController?,
      onProgress: ((Double, Double) -> Void)?,
      onFailure: (() -> Void)?,
      onPlaying: (() -> Void)?,
      videoGravity: AVLayerVideoGravity,
      sourceID: String?,
      attachPan: Bool
    ) {
      // 视频播放期间关闭后台静音保活，避免双音频引擎并发导致音频路由切换卡顿。
      BackgroundKeeper.shared.pauseForVideo()
      let item = AVPlayerItem(url: url)
      item.preferredForwardBufferDuration = preferredForwardBufferDuration
      let player = AVPlayer(playerItem: item)
      player.automaticallyWaitsToMinimizeStalling = true
      vc.player = player
      vc.title = title
      vc.showsPlaybackControls = showsNativeControls
      vc.allowsPictureInPicturePlayback = enablePiP
      if !showsNativeControls, enablePiP, #available(iOS 14.2, *) {
        vc.canStartPictureInPictureAutomaticallyFromInline = true
      }
      vc.modalPresentationStyle = .fullScreen

      owner = vc
      self.controller = controller
      self.onProgress = onProgress
      self.onFailure = onFailure
      self.onPlaying = onPlaying
      currentURL = url
      currentSourceID = sourceID
      controller?.player = player
      controller?.errorMessage = nil
      controller?.flushProgress = { [weak self] in self?.flushProgress() }
      controller?.applyVideoGravity = { [weak self] gravity in self?.setGravity(gravity) }
      setGravity(videoGravity)
      if let item = player.currentItem {
        observeSize(item: item)
        observeStatus(item: item)
        observeStalls(item: item, player: player)
      }
      observeTime(player: player)

      // 下拉返回手势：仅系统原生控件模式自己挂；内置影院模式由 PlayerGestureOverlay
      // 统一处理单击/双击/长按/横滑/下拉，避免两套 UIPanGestureRecognizer 互相抢触摸。
      if attachPan {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(Coordinator.onPan(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        vc.view.addGestureRecognizer(pan)
      }
      player.play()
    }

    /// 同一播放器实例换源：只 replaceCurrentItem，不重建整个 cover。
    func replaceItemIfNeeded(
      in vc: AVPlayerViewController,
      url: URL,
      sourceID: String?,
      preferredForwardBufferDuration: TimeInterval,
      controller: PlayerController?,
      onProgress: ((Double, Double) -> Void)?,
      onFailure: (() -> Void)?,
      onPlaying: (() -> Void)?,
      videoGravity: AVLayerVideoGravity
    ) {
      self.controller = controller
      self.onProgress = onProgress
      self.onFailure = onFailure
      self.onPlaying = onPlaying
      if currentGravity != videoGravity {
        setGravity(videoGravity)
        return
      }
      guard currentURL != url || currentSourceID != sourceID else {
        applyGravity(currentGravity)
        return
      }
      currentURL = url
      currentSourceID = sourceID
      didReportPlaying = false
      didRequestLandscape = false
      sizeObservation = nil
      statusObservation = nil
      clearStallObservers()
      if let observer = timeObserver {
        vc.player?.removeTimeObserver(observer)
        timeObserver = nil
      }

      let item = AVPlayerItem(url: url)
      item.preferredForwardBufferDuration = preferredForwardBufferDuration
      vc.player?.replaceCurrentItem(with: item)
      controller?.errorMessage = nil
      controller?.progress = 0
      controller?.duration = 0
      controller?.isPlaying = true
      if let player = vc.player {
        let rate = controller?.rate ?? 1
        if #available(iOS 16.0, *) { player.defaultRate = rate }
        player.rate = rate
      }
      if let player = vc.player, let item = player.currentItem {
        observeSize(item: item)
        observeStatus(item: item)
        observeStalls(item: item, player: player)
        observeTime(player: player)
      }
      applyGravity(currentGravity)
    }

    /// 统一入口：记录当前偏好并递归应用到 AVPlayerLayer。
    /// 系统未公开 videoGravity 属性，直接操作渲染层是唯一稳定的官方 API 路径。
    func setGravity(_ gravity: AVLayerVideoGravity) {
      currentGravity = gravity
      applyGravity(gravity)
    }

    func applyGravity(_ gravity: AVLayerVideoGravity) {
      guard let view = owner?.view else { return }
      for layer in Self.playerLayers(in: view) { layer.videoGravity = gravity }
    }

    static func playerLayers(in view: UIView) -> [AVPlayerLayer] {
      var result: [AVPlayerLayer] = []
      func walk(_ v: UIView) {
        if let layer = v.layer as? AVPlayerLayer { result.append(layer) }
        func walkLayer(_ layer: CALayer) {
          if let pl = layer as? AVPlayerLayer { result.append(pl) }
          for sub in layer.sublayers ?? [] { walkLayer(sub) }
        }
        for sub in v.layer.sublayers ?? [] { walkLayer(sub) }
        for sub in v.subviews { walk(sub) }
      }
      walk(view)
      return result
    }

    /// 监听视频真实尺寸：仅横屏资源（宽 > 高 ×1.2）请求横屏，竖屏资源不处理。
    func observeSize(item: AVPlayerItem) {
      sizeObservation = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
        guard let self = self, self.autoLandscape, !self.didRequestLandscape else { return }
        let size = item.presentationSize
        guard size.width > 0, size.width > size.height * 1.2 else { return }
        self.didRequestLandscape = true
        OrientationManager.shared.requestLandscape()
        // AVPlayerViewController 在拿到真实 presentationSize 后可能重置 layer 的 gravity，
        // 这里补一次，保证用户选择的填充方式不会被系统悄悄改回留黑边。
        DispatchQueue.main.async { self.applyGravity(self.currentGravity) }
      }
    }

    /// 播放失败给出明确原因，配合 HUD 的「重试 / 换线路」，并写入失败记忆。
    func observeStatus(item: AVPlayerItem) {
      statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
        guard let self else { return }
        if item.status == .failed {
          let message = item.error?.localizedDescription ?? "视频加载失败"
          DispatchQueue.main.async {
            self.controller?.errorMessage = message
            self.onFailure?()
          }
        } else if item.status == .readyToPlay, !self.didReportPlaying {
          // 真正起播成功：清掉该 URL 的失败记忆。
          self.didReportPlaying = true
          DispatchQueue.main.async { self.onPlaying?() }
        }
      }
    }

    /// 播放卡顿观测：记录 stall 与失败原因到调试日志，并轻量重新驱动缓冲。
    /// 不重建 item、不 seek，避免诊断动作本身造成二次卡顿。
    func observeStalls(item: AVPlayerItem, player: AVPlayer) {
      clearStallObservers()
      let center = NotificationCenter.default
      stallObservers.append(center.addObserver(
        forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main
      ) { [weak self, weak player] _ in
        guard let self, let player else { return }
        let now = Date()
        self.stallTimes = self.stallTimes.filter { now.timeIntervalSince($0) < 30 }
        self.stallTimes.append(now)
        DebugLog.shared.add(
          "player",
          "stall #\(self.stallTimes.count) t=\(Int(player.currentTime().seconds)) rate=\(player.rate)"
        )
        if player.rate < 0.01 { player.play() }
      })
      stallObservers.append(center.addObserver(
        forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
      ) { [weak self] note in
        let err = note.userInfo?["AVPlayerItemFailedToPlayToEndTimeErrorKey"] as? Error
        let msg = err?.localizedDescription ?? "视频加载失败"
        DebugLog.shared.add("player", "failedToPlay \(msg)")
        DispatchQueue.main.async { self?.controller?.errorMessage = msg }
      })
    }

    func clearStallObservers() {
      guard !stallObservers.isEmpty else { return }
      let center = NotificationCenter.default
      for observer in stallObservers { center.removeObserver(observer) }
      stallObservers.removeAll()
      stallTimes.removeAll()
    }

    /// 每 1s 回写 HUD 进度；仅在值变化时发布，避免 SwiftUI 每秒两次全量重绘。
    func observeTime(player: AVPlayer) {
      timeObserver = player.addPeriodicTimeObserver(
        forInterval: CMTime(value: 1, timescale: 1), queue: .main
      ) { [weak self] time in
        guard let self else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        let finiteDuration = duration.isFinite ? duration : 0
        if self.controller?.progress ?? -1 != time.seconds { self.controller?.progress = time.seconds }
        if self.controller?.duration ?? -1 != finiteDuration { self.controller?.duration = finiteDuration }
        let playing = player.rate > 0.01
        if self.controller?.isPlaying != playing { self.controller?.isPlaying = playing }
        // 落盘节流：5s 才写一次 UserDefaults。
        let now = Date()
        if now.timeIntervalSince(self.lastProgressWrite) >= 5 {
          self.lastProgressWrite = now
          self.onProgress?(time.seconds, finiteDuration)
        }
      }
    }

    /// 暂停 / 关闭 / 换集时补写一次，保证观看进度不丢。
    func flushProgress() {
      guard let player = owner?.player else { return }
      let raw = player.currentItem?.duration.seconds ?? 0
      let duration = raw.isFinite ? raw : 0
      lastProgressWrite = Date()
      onProgress?(player.currentTime().seconds, duration)
    }

    @objc func onPan(_ gesture: UIPanGestureRecognizer) {
      guard let view = gesture.view else { return }
      switch gesture.state {
      case .began:
        let p = gesture.location(in: view)
        startY = p.y
        startX = p.x
      case .ended:
        let t = gesture.translation(in: view)
        // 向下拖动超过阈值 + 纵向位移占主导 → 关闭返回。
        let downward = t.y > 90
        let mostlyVertical = t.y > abs(t.x) * 1.2
        let fromUpper = startY < view.bounds.height * 0.7
        guard downward, mostlyVertical, fromUpper else { return }
        // 优先走 SwiftUI 回调（清空 binding → 自动 dismiss），
        // 保证状态一致；没有回调时才退回 UIKit 直接 dismiss。
        if let onClose {
          onClose()
        } else {
          owner?.dismiss(animated: true)
        }
      default:
        break
      }
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }
  }
}

/// 原生播放器模式的规范呈现方式：由 UIKit 真正 modal present AVPlayerViewController，
/// 这样系统自带的「完成」按钮与下拉关闭一定会显示且能可靠返回，
/// 不再需要在画面上叠加自绘关闭键（用户反馈「多一个关闭按键，并且无法返回」）。
struct NativeSystemPlayer: UIViewControllerRepresentable {
  let url: URL
  let title: String?
  let onClose: () -> Void
  var enablePiP: Bool = true
  var controller: PlayerController?
  var onProgress: ((Double, Double) -> Void)?
  var onFailure: (() -> Void)?
  var onPlaying: (() -> Void)?
  var sourceID: String? = nil
  var videoGravity: AVLayerVideoGravity = PlayerVideoGravity.current.layerValue

  func makeCoordinator() -> SystemPlayer.Coordinator {
    let c = SystemPlayer.Coordinator(onClose: onClose, autoLandscape: true)
    c.onDismiss = onClose
    return c
  }

  func makeUIViewController(context: Context) -> Host {
    let host = Host()
    host.coordinator = context.coordinator
    return host
  }

  func updateUIViewController(_ host: Host, context: Context) {
    let c = context.coordinator
    c.onDismiss = onClose
    let url = self.url
    let title = self.title
    let enablePiP = self.enablePiP
    let controller = self.controller
    let onProgress = self.onProgress
    let onFailure = self.onFailure
    let onPlaying = self.onPlaying
    let sourceID = self.sourceID
    let videoGravity = self.videoGravity
    host.presentPlayer = { [weak host] in
      guard let host, host.presentedViewController == nil else { return }
      let vc = NativeAVPlayerViewController()
      vc.onDismiss = { c.onDismiss?() }
      c.configure(
        vc,
        url: url,
        title: title,
        enablePiP: enablePiP,
        showsNativeControls: true,
        preferredForwardBufferDuration: 0,
        controller: controller,
        onProgress: onProgress,
        onFailure: onFailure,
        onPlaying: onPlaying,
        videoGravity: videoGravity,
        sourceID: sourceID,
        attachPan: true
      )
      host.present(vc, animated: false)
      vc.presentationController?.delegate = c
    }
    if let av = host.presentedViewController as? AVPlayerViewController {
      c.replaceItemIfNeeded(
        in: av,
        url: url,
        sourceID: sourceID,
        preferredForwardBufferDuration: 0,
        controller: controller,
        onProgress: onProgress,
        onFailure: onFailure,
        onPlaying: onPlaying,
        videoGravity: videoGravity
      )
    }
  }

  static func dismantleUIViewController(_ host: Host, coordinator: SystemPlayer.Coordinator) {
    coordinator.flushProgress()
    let av = host.presentedViewController as? AVPlayerViewController
    av?.player?.pause()
    coordinator.sizeObservation = nil
    coordinator.statusObservation = nil
    coordinator.clearStallObservers()
    if let observer = coordinator.timeObserver {
      av?.player?.removeTimeObserver(observer)
      coordinator.timeObserver = nil
    }
    coordinator.controller?.player = nil
    coordinator.controller?.flushProgress = nil
    coordinator.controller?.applyVideoGravity = nil
    OrientationManager.shared.lockPortrait()
    BackgroundKeeper.shared.resumeAfterVideo()
  }

  /// 捕获系统「完成」按钮触发的 dismiss（presentationControllerDidDismiss 只覆盖交互手势）。
  final class NativeAVPlayerViewController: AVPlayerViewController {
    var onDismiss: (() -> Void)?
    override func viewDidDisappear(_ animated: Bool) {
      super.viewDidDisappear(animated)
      onDismiss?()
    }
  }

  final class Host: UIViewController {
    var coordinator: SystemPlayer.Coordinator?
    var presentPlayer: (() -> Void)?

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      guard presentedViewController == nil else { return }
      presentPlayer?()
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      coordinator?.onDismiss?()
    }
  }
}
