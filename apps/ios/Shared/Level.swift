import Foundation

enum Level {
    /// Loudness for a meter: -55...-15 dB as 0...1.
    static func of(_ pcm: [Float]) -> Float {
        guard !pcm.isEmpty else { return 0 }
        let rms = (pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot()
        return max(0, min(1, (20 * log10(max(rms, 1e-6)) + 55) / 40))
    }
}
