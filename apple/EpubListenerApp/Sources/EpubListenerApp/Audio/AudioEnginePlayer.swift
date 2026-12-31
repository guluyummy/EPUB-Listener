import Accelerate
import AVFoundation
import Foundation
import MediaPlayer

/// Native Apple audio playback coordinator (shared across iOS and macOS):
/// - Configures `AVAudioSession` (`.playback` + `.spokenAudio`) on iOS for silent-switch & lock-screen playback.
/// - Plays Rust-synthesized WAV/PCM buffers via `AVAudioEngine` + `AVAudioPlayerNode` + `AVAudioUnitTimePitch`,
///   reconnecting format cleanly for 16kHz/24kHz/48kHz audio files without distortion or temp-file leaks.
/// - Supports zero-config native `AVSpeechSynthesizer` when in `.system` mode.
/// - Publishes Now Playing metadata and responds to hardware/lock-screen media commands.
final class AudioEnginePlayer: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onSentenceFinished: (() -> Void)?
    var onRemoteTogglePlayPause: (() -> Void)?
    var onRemoteNext: (() -> Void)?
    var onRemotePrevious: (() -> Void)?

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let speechSynthesizer = AVSpeechSynthesizer()

    private var connectedFormat: AVAudioFormat?
    private var connectedThroughTimePitch: Bool = false
    private var hasScheduledAudio: Bool = false
    private var activeTempURL: URL?
    private var currentSpeed: Float = 1.0
    private var activeToken: UInt64 = 0
    private var isPaused = false

    override init() {
        super.init()
        speechSynthesizer.delegate = self
        configureAudioSessionIfNeeded()
        setupAudioEngine()
        setupRemoteCommands()
    }

    private func configureAudioSessionIfNeeded() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        #endif
    }

    private func setupAudioEngine() {
        engine.attach(playerNode)
        engine.attach(timePitch)
        timePitch.overlap = 12.0
        timePitch.bypass = true
        engine.connect(playerNode, to: engine.mainMixerNode, format: nil)
        connectedThroughTimePitch = false
    }

    private func reconnectIfNeeded(for format: AVAudioFormat, useTimePitch: Bool) {
        if let existing = connectedFormat,
           existing.sampleRate == format.sampleRate,
           existing.channelCount == format.channelCount,
           connectedThroughTimePitch == useTimePitch {
            return
        }
        engine.stop()
        engine.disconnectNodeOutput(playerNode)
        engine.disconnectNodeOutput(timePitch)
        if useTimePitch {
            timePitch.bypass = false
            engine.connect(playerNode, to: timePitch, format: format)
            engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        } else {
            timePitch.bypass = true
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        }
        connectedFormat = format
        connectedThroughTimePitch = useTimePitch
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.onRemoteTogglePlayPause?() }
            return .success
        }
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.onRemoteTogglePlayPause?() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.onRemoteTogglePlayPause?() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.onRemoteNext?() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.onRemotePrevious?() }
            return .success
        }
    }

    func updateNowPlaying(bookTitle: String, chapterTitle: String, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapterTitle,
            MPMediaItemPropertyAlbumTitle: bookTitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(currentSpeed) : 0.0,
        ]
        info[MPMediaItemPropertyMediaType] = MPMediaType.audioBook.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setSpeed(_ speed: Float) {
        currentSpeed = max(0.5, min(2.5, speed))
        timePitch.rate = currentSpeed
        timePitch.bypass = abs(currentSpeed - 1.0) < 0.001
    }

    func speakSystem(text: String, speed: Float) {
        stopInternal()
        configureAudioSessionIfNeeded()
        currentSpeed = max(0.5, min(2.5, speed))
        isPaused = false
        activeToken &+= 1

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = selectVoice(for: text)
        let mapped = AVSpeechUtteranceDefaultSpeechRate * currentSpeed
        utterance.rate = max(AVSpeechUtteranceMinimumSpeechRate, min(AVSpeechUtteranceMaximumSpeechRate, mapped))
        speechSynthesizer.speak(utterance)
    }

    func playAudioData(_ data: Data, speed: Float) throws {
        stopInternal()
        configureAudioSessionIfNeeded()
        currentSpeed = max(0.5, min(2.5, speed))
        timePitch.rate = currentSpeed
        let useTimePitch = abs(currentSpeed - 1.0) >= 0.001
        timePitch.bypass = !useTimePitch
        isPaused = false
        activeToken &+= 1
        let token = activeToken

        // Fast path: decode 16-bit PCM WAV directly in memory (zero disk I/O).
        if let buffer = decodePCM16WavBuffer(data) {
            reconnectIfNeeded(for: buffer.format, useTimePitch: useTimePitch)
            if !engine.isRunning {
                try engine.start()
            }
            playerNode.stop()
            hasScheduledAudio = true
            playerNode.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.activeToken == token else { return }
                    self.hasScheduledAudio = false
                    self.onSentenceFinished?()
                }
            }
            playerNode.play()
            return
        }

        // Fallback for non-WAV online streams (e.g. MP3/AAC).
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("epub_core_\(UUID().uuidString).audio")
        try data.write(to: tempURL, options: .atomic)
        activeTempURL = tempURL

        do {
            let audioFile = try AVAudioFile(forReading: tempURL)
            reconnectIfNeeded(for: audioFile.processingFormat, useTimePitch: useTimePitch)
            if !engine.isRunning {
                try engine.start()
            }
            playerNode.stop()
            hasScheduledAudio = true
            playerNode.scheduleFile(audioFile, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                try? FileManager.default.removeItem(at: tempURL)
                DispatchQueue.main.async {
                    guard let self, self.activeToken == token else { return }
                    self.hasScheduledAudio = false
                    if self.activeTempURL == tempURL {
                        self.activeTempURL = nil
                    }
                    self.onSentenceFinished?()
                }
            }
            playerNode.play()
        } catch {
            cleanupActiveTempFile()
            throw error
        }
    }

    /// Zero-copy-header RIFF/WAVE 16-bit PCM decoder using Accelerate SIMD (`vDSP_vflt16`).
    private func decodePCM16WavBuffer(_ data: Data) -> AVAudioPCMBuffer? {
        guard data.count > 44 else { return nil }
        return data.withUnsafeBytes { raw -> AVAudioPCMBuffer? in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            guard base[0] == 0x52, base[1] == 0x49, base[2] == 0x46, base[3] == 0x46, // RIFF
                  base[8] == 0x57, base[9] == 0x41, base[10] == 0x56, base[11] == 0x45 // WAVE
            else { return nil }

            var audioFormat: UInt16 = 0
            var channels: UInt16 = 0
            var sampleRate: UInt32 = 0
            var bitsPerSample: UInt16 = 0
            var dataOffset = 0
            var dataSize = 0

            var offset = 12
            while offset + 8 <= data.count {
                let id0 = base[offset], id1 = base[offset + 1], id2 = base[offset + 2], id3 = base[offset + 3]
                let chunkSize = Int(UInt32(base[offset + 4]) | (UInt32(base[offset + 5]) << 8)
                    | (UInt32(base[offset + 6]) << 16) | (UInt32(base[offset + 7]) << 24))
                let body = offset + 8
                guard body + chunkSize <= data.count else { break }

                if id0 == 0x66 && id1 == 0x6D && id2 == 0x74 && id3 == 0x20 && chunkSize >= 16 { // "fmt "
                    audioFormat = UInt16(base[body]) | (UInt16(base[body + 1]) << 8)
                    channels = UInt16(base[body + 2]) | (UInt16(base[body + 3]) << 8)
                    sampleRate = UInt32(base[body + 4]) | (UInt32(base[body + 5]) << 8)
                        | (UInt32(base[body + 6]) << 16) | (UInt32(base[body + 7]) << 24)
                    bitsPerSample = UInt16(base[body + 14]) | (UInt16(base[body + 15]) << 8)
                } else if id0 == 0x64 && id1 == 0x61 && id2 == 0x74 && id3 == 0x61 { // "data"
                    dataOffset = body
                    dataSize = chunkSize
                    break
                }
                offset = body + chunkSize + (chunkSize & 1)
            }

            guard audioFormat == 1, channels == 1, bitsPerSample == 16, sampleRate > 0, dataSize >= 2 else {
                return nil
            }
            let frameCount = dataSize / 2
            guard let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Double(sampleRate),
                channels: 1,
                interleaved: false
            ), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
                  let dst = buffer.floatChannelData?[0]
            else { return nil }

            buffer.frameLength = AVAudioFrameCount(frameCount)
            let srcInt16 = (raw.baseAddress! + dataOffset).assumingMemoryBound(to: Int16.self)
            vDSP_vflt16(srcInt16, 1, dst, 1, vDSP_Length(frameCount))
            var scale: Float = 1.0 / 32768.0
            vDSP_vsmul(dst, 1, &scale, dst, 1, vDSP_Length(frameCount))
            return buffer
        }
    }

    func pause() {
        isPaused = true
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.pauseSpeaking(at: .word)
        }
        if playerNode.isPlaying {
            playerNode.pause()
        }
    }

    func resume() -> Bool {
        guard isPaused else { return false }
        isPaused = false
        if speechSynthesizer.isPaused {
            speechSynthesizer.continueSpeaking()
            return true
        }
        if hasScheduledAudio || activeTempURL != nil {
            try? engine.start()
            playerNode.play()
            return true
        }
        return false
    }

    func stop() {
        stopInternal()
    }

    private func stopInternal() {
        activeToken &+= 1
        isPaused = false
        hasScheduledAudio = false
        if speechSynthesizer.isSpeaking || speechSynthesizer.isPaused {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        if playerNode.isPlaying {
            playerNode.stop()
        }
        cleanupActiveTempFile()
    }

    private func cleanupActiveTempFile() {
        if let url = activeTempURL {
            try? FileManager.default.removeItem(at: url)
            activeTempURL = nil
        }
    }

    private func selectVoice(for text: String) -> AVSpeechSynthesisVoice? {
        let hasCJK = text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
        let lang = hasCJK ? "zh-CN" : "en-US"
        return AVSpeechSynthesisVoice(language: lang)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let token = activeToken
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activeToken == token, !self.isPaused else { return }
            self.onSentenceFinished?()
        }
    }
}
