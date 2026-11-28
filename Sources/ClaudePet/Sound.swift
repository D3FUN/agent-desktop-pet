import AVFoundation

/// Короткие 8-битные сигналы, синтезированные кодом (прямоугольная волна).
/// По умолчанию выключены. Аудиодвижок работает только пока звучит сигнал.
final class Sound {
    static let shared = Sound()

    enum Effect: String { case jump, done, level, error }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate = 44_100.0
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    private var attached = false
    private var stopWork: DispatchWorkItem?

    func play(_ effect: Effect) {
        let s = Settings.shared
        guard s.soundsEnabled, s.soundVolume > 0.01, !s.quietMode else { return }
        if !attached {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            attached = true
        }
        if !engine.isRunning {
            do { try engine.start() } catch {
                Diagnostics.shared.log("Звук: не удалось запустить — \(error.localizedDescription)")
                return
            }
        }
        player.scheduleBuffer(buffer(for: effect, volume: Float(s.soundVolume)), at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
        if effect != .jump { Diagnostics.shared.log("Звук: \(effect.rawValue)") }
        // Через 3 с тишины останавливаем движок, чтобы не держать процессор.
        stopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.player.stop()
            self?.engine.stop()
        }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// Ноты: частота (Гц) и длительность (с).
    private func notes(_ e: Effect) -> [(Double, Double)] {
        switch e {
        case .jump: return [(660, 0.04), (990, 0.06)]
        case .done: return [(523, 0.08), (659, 0.08), (784, 0.16)]
        case .level: return [(523, 0.09), (659, 0.09), (784, 0.09), (1047, 0.28)]
        case .error: return [(330, 0.12), (220, 0.24)]
        }
    }

    private func buffer(for e: Effect, volume: Float) -> AVAudioPCMBuffer {
        let seq = notes(e)
        let total = AVAudioFrameCount(seq.reduce(0) { $0 + $1.1 } * sampleRate)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: total)!
        buf.frameLength = total
        let out = buf.floatChannelData![0]
        var i = 0
        for (freq, dur) in seq {
            let n = Int(dur * sampleRate)
            let period = sampleRate / freq
            for k in 0..<n where i < Int(total) {
                // Прямоугольная волна с короткой атакой и затуханием — без щелчков.
                let square: Float = (Double(k).truncatingRemainder(dividingBy: period) < period / 2) ? 1 : -1
                let attack = min(1, Float(k) / 200)
                let release = min(1, Float(n - k) / 400)
                out[i] = square * 0.18 * volume * attack * release
                i += 1
            }
        }
        return buf
    }
}
