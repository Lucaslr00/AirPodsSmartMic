import AVFoundation
import Foundation

enum ChimeStyle {
    case deskMode
    case walkMode
    case mute
    case unmute
    case postureAlert
    case lowBattery
}

final class SoundEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate: Double = 44100.0
    private let format: AVAudioFormat
    private var isStarted = false

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.65
    }

    func play(_ style: ChimeStyle) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.playSync(style)
        }
    }

    private func playSync(_ style: ChimeStyle) {
        if !isStarted {
            do {
                try engine.start()
                isStarted = true
            } catch {
                return
            }
        }

        let notes: [(freq: Double, duration: Double, delay: Double, gain: Float)]
        switch style {
        case .deskMode:
            // Two soft ascending tones (answer/connect feel)
            notes = [
                (523.25, 0.085, 0.0, 0.25),
                (659.25, 0.125, 0.075, 0.28)
            ]
        case .walkMode:
            // Two soft descending tones (switch/end feel)
            notes = [
                (587.33, 0.085, 0.0, 0.25),
                (440.00, 0.125, 0.075, 0.26)
            ]
        case .mute:
            // AirPods-like double pulse down for mute
            notes = [
                (620.0, 0.055, 0.0, 0.24),
                (460.0, 0.075, 0.065, 0.22)
            ]
        case .unmute:
            // AirPods-like double pulse up for unmute
            notes = [
                (460.0, 0.055, 0.0, 0.22),
                (660.0, 0.075, 0.065, 0.26)
            ]
        case .postureAlert:
            // Warm gentle reminder tone
            notes = [
                (392.0, 0.11, 0.0, 0.22),
                (493.88, 0.14, 0.12, 0.20)
            ]
        case .lowBattery:
            // Three soft descending pulses
            notes = [
                (523.25, 0.07, 0.0, 0.24),
                (440.00, 0.07, 0.09, 0.22),
                (349.23, 0.13, 0.18, 0.22)
            ]
        }

        guard let buffer = renderBuffer(notes: notes) else { return }
        if !player.isPlaying {
            player.play()
        }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }

    private func renderBuffer(notes: [(freq: Double, duration: Double, delay: Double, gain: Float)]) -> AVAudioPCMBuffer? {
        let totalDuration = notes.map { $0.delay + $0.duration }.max() ?? 0.2
        let frameCount = AVAudioFrameCount(totalDuration * sampleRate) + 64
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return nil }

        for i in 0..<Int(frameCount) {
            channel[i] = 0
        }

        for note in notes {
            let startFrame = Int(note.delay * sampleRate)
            let noteFrames = Int(note.duration * sampleRate)
            let attackFrames = max(1, Int(0.012 * sampleRate))
            let releaseFrames = max(1, Int(0.045 * sampleRate))

            for i in 0..<noteFrames {
                let idx = startFrame + i
                if idx >= Int(frameCount) { break }
                let t = Double(i) / sampleRate
                let sine = sin(2.0 * Double.pi * note.freq * t)
                let harmonic = 0.18 * sin(4.0 * Double.pi * note.freq * t)

                var env: Double = 1.0
                if i < attackFrames {
                    env = Double(i) / Double(attackFrames)
                } else if i > noteFrames - releaseFrames {
                    env = Double(noteFrames - i) / Double(releaseFrames)
                }

                channel[idx] += Float((sine + harmonic) * env) * note.gain
            }
        }

        return buffer
    }
}
