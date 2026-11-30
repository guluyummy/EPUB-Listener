import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioSessionChannel: FlutterMethodChannel?
  private var keepAlivePlayer: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureBackgroundAudioSession()
    observeAudioSessionNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func configureBackgroundAudioSession() {
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .spokenAudio, options: [])
      try session.setActive(true)
    } catch {
      NSLog("[AudioSession] 配置后台播放会话失败: %@", error.localizedDescription)
    }
  }

  private func observeAudioSessionNotifications() {
    let nc = NotificationCenter.default
    nc.addObserver(
      self,
      selector: #selector(handleAudioInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
    nc.addObserver(
      self,
      selector: #selector(handleRouteChange(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance()
    )
  }

  @objc private func handleAudioInterruption(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
          let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
      return
    }
    switch type {
    case .began:
      DispatchQueue.main.async { [weak self] in
        self?.audioSessionChannel?.invokeMethod("onInterruptionBegan", arguments: nil)
      }
    case .ended:
      configureBackgroundAudioSession()
      let optsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      let opts = AVAudioSession.InterruptionOptions(rawValue: optsRaw)
      let shouldResume = opts.contains(.shouldResume)
      DispatchQueue.main.async { [weak self] in
        self?.audioSessionChannel?.invokeMethod(
          "onInterruptionEnded",
          arguments: ["shouldResume": shouldResume]
        )
      }
    @unknown default:
      break
    }
  }

  @objc private func handleRouteChange(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
          let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else {
      return
    }
    if reason == .oldDeviceUnavailable {
      DispatchQueue.main.async { [weak self] in
        self?.audioSessionChannel?.invokeMethod("onRouteOldDeviceUnavailable", arguments: nil)
      }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.epub_listener/audio_session",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "startKeepAlive":
        self?.startNativeKeepAlive()
        result(nil)
      case "stopKeepAlive":
        self?.stopNativeKeepAlive()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    audioSessionChannel = channel
  }

  private func startNativeKeepAlive() {
    if let player = keepAlivePlayer, player.isPlaying {
      return
    }
    do {
      let wavUrl = try ensureLowLevelKeepAliveWav()
      let player = try AVAudioPlayer(contentsOf: wavUrl)
      player.numberOfLoops = -1
      player.volume = 0.01
      player.prepareToPlay()
      let started = player.play()
      keepAlivePlayer = player
      NSLog("[KeepAlive] 原生 AVAudioPlayer 启动=%@ (volume=%.2f, loops=%ld)",
            started ? "true" : "false", player.volume, player.numberOfLoops)
    } catch {
      NSLog("[KeepAlive] 原生 AVAudioPlayer 启动失败: %@", error.localizedDescription)
    }
  }

  private func stopNativeKeepAlive() {
    guard let player = keepAlivePlayer else { return }
    if player.isPlaying {
      player.stop()
    }
    keepAlivePlayer = nil
    NSLog("[KeepAlive] 原生 AVAudioPlayer 已停止释放")
  }

  /// 生成 1 秒 16kHz 16-bit mono 低电平微弱底噪 WAV（±1 LSB，非全零空数据，防止被 iOS 优化挂起）。
  private func ensureLowLevelKeepAliveWav() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("epub_listener_native_keepalive.wav")
    let sampleRate: UInt32 = 16000
    let sampleCount = 16000
    let dataBytes = UInt32(sampleCount * 2)
    let expectedSize = 44 + Int(dataBytes)
    if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
       let size = attrs[.size] as? Int,
       size == expectedSize {
      return url
    }

    var data = Data(capacity: expectedSize)
    data.append("RIFF".data(using: .ascii)!)
    var chunkSize = (36 + dataBytes).littleEndian
    data.append(Data(bytes: &chunkSize, count: 4))
    data.append("WAVE".data(using: .ascii)!)
    data.append("fmt ".data(using: .ascii)!)
    var subchunk1Size = UInt32(16).littleEndian
    data.append(Data(bytes: &subchunk1Size, count: 4))
    var audioFormat = UInt16(1).littleEndian
    data.append(Data(bytes: &audioFormat, count: 2))
    var numChannels = UInt16(1).littleEndian
    data.append(Data(bytes: &numChannels, count: 2))
    var sr = sampleRate.littleEndian
    data.append(Data(bytes: &sr, count: 4))
    var byteRate = (sampleRate * 2).littleEndian
    data.append(Data(bytes: &byteRate, count: 4))
    var blockAlign = UInt16(2).littleEndian
    data.append(Data(bytes: &blockAlign, count: 2))
    var bitsPerSample = UInt16(16).littleEndian
    data.append(Data(bytes: &bitsPerSample, count: 2))
    data.append("data".data(using: .ascii)!)
    var subchunk2Size = dataBytes.littleEndian
    data.append(Data(bytes: &subchunk2Size, count: 4))

    for i in 0..<sampleCount {
      var sample: Int16 = (i % 2 == 0) ? 1 : -1
      var le = sample.littleEndian
      data.append(Data(bytes: &le, count: 2))
    }
    try data.write(to: url, options: .atomic)
    return url
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }
}
