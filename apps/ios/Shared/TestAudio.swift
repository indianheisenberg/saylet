#if DEBUG
import AVFoundation

enum TestAudio {
    static func read(_ path: String) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
              (try? f.read(into: b)) != nil, let d = b.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: d[0], count: Int(b.frameLength)))
    }
}
#endif
