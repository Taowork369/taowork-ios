import AVFoundation
import Foundation
import UIKit

/// 后台保活：让小豆跨网中继在 App 退到后台 / 锁屏后仍能收到并执行指令。
///
/// 原理：`project.yml` 声明 `UIBackgroundModes: [audio]` 后，只要 App 正在播放音频，
/// iOS 就不会挂起进程。这里用 AVAudioEngine 持续渲染全零 PCM（完全静音），
/// 并以 `.mixWithOthers` 激活播放会话，不打断用户正在听的音乐。
/// 进程存活期间中继长轮询（RelayClient）继续运行，指令照常在主线程执行。
///
/// 边界：用户上滑强杀 App、系统内存吃紧回收、重启手机后保活失效，需要重新打开 App；
/// 静音音频被来电/闹钟打断时会在中断结束后自动恢复。
final class BackgroundKeeper {
  static let shared = BackgroundKeeper()

  private var engine: AVAudioEngine?
  private var sourceNode: AVAudioSourceNode?
  private var observers: [NSObjectProtocol] = []
  private var observing = false
  private var sessionConfigured = false
  private var retryAttempt = 0
  /// 视频播放期间挂起静音保活：AVPlayer 已持有 .playback 会话，无需双音频引擎并发。
  private var pausedForVideo = false
  private var resumeWork: DispatchWorkItem?

  private init() {}

  /// 任意线程可调用；幂等，重复调用只保证引擎在跑。
  func start() {
    if Thread.isMainThread {
      startOnMain()
    } else {
      DispatchQueue.main.async { [weak self] in self?.startOnMain() }
    }
  }

  /// 进入视频播放器：停止静音 PCM 引擎，并阻止音频中断恢复把它重新拉起。
  func pauseForVideo() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pausedForVideo = true
      self.resumeWork?.cancel()
      self.resumeWork = nil
      guard let engine, engine.isRunning else { return }
      engine.stop()
      DebugLog.shared.add("bg", "视频播放中，暂停静音保活")
    }
  }

  /// 退出视频播放器：延迟恢复，避免切播放器模式时短暂重建引擎引发音频抖动。
  func resumeAfterVideo() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pausedForVideo = false
      self.resumeWork?.cancel()
      let work = DispatchWorkItem { [weak self] in
        guard let self, !self.pausedForVideo,
              UIApplication.shared.applicationState == .active else { return }
        self.start()
      }
      self.resumeWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }
  }

  // MARK: - 主线程实现

  private func startOnMain() {
    guard !pausedForVideo else { return }
    observeIfNeeded()
    configureSessionIfNeeded()
    if let engine, engine.isRunning { return }
    startEngine()
  }

  private func observeIfNeeded() {
    guard !observing else { return }
    observing = true
    let center = NotificationCenter.default

    observers.append(center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] note in
      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      let type = raw.flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
      DebugLog.shared.add("bg", "audio interruption \(type == .ended ? "ended" : "began")")
      // 中断（来电、闹钟、其他 App 抢占）结束后强制重建输出，避免引擎假运行。
      if type == .ended { self?.recover(force: true) }
    })

    observers.append(center.addObserver(
      forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
    ) { [weak self] _ in
      DebugLog.shared.add("bg", "media services reset")
      guard let self else { return }
      self.engine = nil
      self.sourceNode = nil
      self.sessionConfigured = false
      self.startOnMain()
    })

    observers.append(center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      if let engine = self.engine, engine.isRunning { return }
      self.recover(force: false)
    })
  }

  private func configureSessionIfNeeded() {
    guard !sessionConfigured else { return }
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
      sessionConfigured = true
    } catch {
      DebugLog.shared.add("bg", "audio session 配置失败：\(error.localizedDescription)")
    }
  }

  private func startEngine() {
    let engine = AVAudioEngine()
    // 功耗优化：保活只需要音频会话保持活跃，不需要 CD 级采样率。
    // 44100Hz 每秒约 44 次渲染回调、持续唤醒 CPU 与音频硬件；8000Hz 单声道静音
    // 同样满足 UIBackgroundModes: audio 保活，回调频率降至约 1/5，显著降低待机功耗。
    let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
    let silence = AVAudioSourceNode(format: format) { _, _, _, audioBufferList -> OSStatus in
      let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
      for buffer in buffers {
        if let data = buffer.mData {
          memset(data, 0, Int(buffer.mDataByteSize))
        }
      }
      return noErr
    }
    engine.attach(silence)
    engine.connect(silence, to: engine.mainMixerNode, format: format)
    engine.prepare()
    do {
      try engine.start()
      self.engine = engine
      self.sourceNode = silence
      retryAttempt = 0
      DebugLog.shared.add("bg", "静音保活已启动")
    } catch {
      DebugLog.shared.add("bg", "静音保活启动失败：\(error.localizedDescription)")
      scheduleRetry()
    }
  }

  /// 引擎已被打断/停止时重新拉起；force 为 true 时无论 isRunning 都重建输出。
  private func recover(force: Bool) {
    guard !pausedForVideo else { return }
    if !force, let engine, engine.isRunning { return }
    sessionConfigured = false
    configureSessionIfNeeded()
    guard let engine else {
      startEngine()
      return
    }
    if engine.isRunning { engine.stop() }
    engine.prepare()
    do {
      try engine.start()
      retryAttempt = 0
      DebugLog.shared.add("bg", "静音保活已恢复")
    } catch {
      DebugLog.shared.add("bg", "静音保活恢复失败：\(error.localizedDescription)")
      self.engine = nil
      self.sourceNode = nil
      scheduleRetry()
    }
  }

  /// 启动失败时有限次重试（3s/10s/30s 各一次），避免失败时紧循环刷日志。
  private func scheduleRetry() {
    guard retryAttempt < 3, !pausedForVideo else { return }
    let delay: TimeInterval = retryAttempt == 0 ? 3 : (retryAttempt == 1 ? 10 : 30)
    retryAttempt += 1
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self, !self.pausedForVideo else { return }
      guard self.engine?.isRunning != true else { return }
      self.sessionConfigured = false
      self.configureSessionIfNeeded()
      if let engine = self.engine {
        engine.prepare()
        do {
          try engine.start()
          self.retryAttempt = 0
          DebugLog.shared.add("bg", "静音保活重试成功")
        } catch {
          self.scheduleRetry()
        }
      } else {
        self.startEngine()
      }
    }
  }
}
