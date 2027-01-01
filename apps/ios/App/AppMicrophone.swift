import AVFAudio

/// The app's microphone. It can stay open in the background, so that the keyboard can start a dictation without
/// opening the app: iOS lets a background app go on recording, but not begin. Sound is dropped unless `capturing`.
final class AppMicrophone: @unchecked Sendable {
    /// Mono, 16 kHz, on an audio thread.
    var onSound: (([Float]) -> Void)?
    /// Something else took the microphone, such as a call. On the main queue.
    var onLost: (() -> Void)?

    private let lock = NSLock()
    private var capturingNow = false
    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []

    var isOpen: Bool { engine != nil }
    var capturing: Bool {
        get { lock.withLock { capturingNow } }
        set { lock.withLock { capturingNow = newValue } }
    }

    func open() throws {
        guard engine == nil else { return }
        #if DEBUG
        if UserDefaults.standard.string(forKey: "testAudio") != nil || Preferences(group: Bridge()?.group).testAudio != nil {
            engine = AVAudioEngine() // a simulator may have no microphone; the test's recording takes its place
            return
        }
        #endif
        let session = AVAudioSession.sharedInstance()
        // music goes on playing, at full quality
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)
        do { try begin() } catch {
            close()
            throw error
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
                if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.lost() }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.lost() },
            // other headphones: go on with the new device
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
                guard let self, let e = self.engine, n.object as? AVAudioEngine === e else { return }
                e.inputNode.removeTap(onBus: 0)
                e.stop()
                do { try self.begin() } catch { self.lost() }
            },
        ]
    }

    func close() {
        capturing = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let e = engine else { return }
        engine = nil
        #if DEBUG
        if !e.isRunning { return }
        #endif
        e.inputNode.removeTap(onBus: 0)
        e.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func lost() {
        onLost?()
        close()
    }

    private func begin() throws {
        let e = AVAudioEngine()
        let from = e.inputNode.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: from.sampleRate, channels: 1, interleaved: false),
              let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: mono, to: to)
        else { throw CoreError(message: "The microphone isn't available") }
        e.inputNode.installTap(onBus: 0, bufferSize: 2048, format: from) { [weak self] buffer, _ in
            guard let self, self.capturing, buffer.frameLength > 0, let data = buffer.floatChannelData,
                  let one = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
                  let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / from.sampleRate) + 64)
            else { return }
            one.frameLength = buffer.frameLength
            for i in 0..<Int(buffer.frameLength) { one.floatChannelData![0][i] = data[0][i * buffer.stride] }
            var given = false
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : one
            }
            self.onSound?(Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))))
        }
        e.prepare()
        try e.start()
        engine = e
    }
}
