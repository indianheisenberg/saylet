import AVFoundation

/// Records the microphone as mono 16 kHz floats. All work happens on its own queue, so a slow device (Bluetooth)
/// never blocks the keyboard.
final class Recorder: @unchecked Sendable {
    /// Loudness, 0...1, a few times per second. Called on the main queue.
    var onLevel: ((Float) -> Void)?

    private let queue = DispatchQueue(label: "app.saylet.audio", qos: .userInteractive)
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var samples: [Float] = []

    func start(failed: @escaping (String) -> Void) {
        queue.async { [self] in
            lock.withLock { samples.removeAll(keepingCapacity: true) }
            do {
                try begin()
            } catch {
                engine = nil
                let message = (error as? CoreError)?.message ?? "The microphone couldn't be started"
                DispatchQueue.main.async { failed(message) }
            }
        }
    }

    /// Stops and hands over the recording, on the main queue. `tail`: how long to go on listening first, for the end
    /// of the last word.
    func stop(tail: TimeInterval = 0.15, _ done: @escaping ([Float]) -> Void) {
        queue.asyncAfter(deadline: .now() + tail) { [self] in
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            engine = nil
            let pcm = lock.withLock { samples }
            DispatchQueue.main.async { done(pcm) }
        }
    }

    private func begin() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0 else { throw CoreError(message: "No microphone found") }
        guard let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: from.sampleRate, channels: 1, interleaved: false),
              let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: mono, to: to)
        else { throw CoreError(message: "This microphone's format isn't supported") }

        input.installTap(onBus: 0, bufferSize: 1024, format: from) { [weak self] buffer, _ in
            guard let self, let data = buffer.floatChannelData, buffer.frameLength > 0,
                  let one = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
                  let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / from.sampleRate) + 64)
            else { return }
            // the first channel alone: mixing an array of microphones can cancel the voice out
            one.frameLength = buffer.frameLength
            let step = buffer.stride
            for i in 0..<Int(buffer.frameLength) { one.floatChannelData![0][i] = data[0][i * step] }

            var given = false
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : one
            }
            let pcm = Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
            guard !pcm.isEmpty else { return }
            self.lock.withLock { self.samples.append(contentsOf: pcm) }
            let rms = (pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot()
            let level = max(0, min(1, (20 * log10(max(rms, 1e-6)) + 55) / 40)) // -55...-15 dB
            DispatchQueue.main.async { self.onLevel?(level) }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }
}
