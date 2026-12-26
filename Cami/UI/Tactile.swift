import AudioToolbox
import UIKit

/// Trillingen en klikgeluiden van de bediening. Geluid volgt de stille stand van de iPhone.
@MainActor
final class Tactile {
    static let shared = Tactile()

    private let light = UIImpactFeedbackGenerator(style: .rigid)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private var tickSound: SystemSoundID = 0
    private var keySound: SystemSoundID = 0

    private init() {
        tickSound = Self.sound(named: "tick", ClickSound.wav(frequency: 3200, duration: 0.012, volume: 0.22))
        keySound = Self.sound(named: "key", ClickSound.wav(frequency: 900, duration: 0.03, volume: 0.4))
    }

    func prepare() {
        light.prepare()
        heavy.prepare()
    }

    /// Eén ribbel van het wiel. Hele streken voelen zwaarder.
    func notch(major: Bool) {
        light.impactOccurred(intensity: major ? 0.9 : 0.45)
        light.prepare()
        play(tickSound)
    }

    func wheelStop() {
        heavy.impactOccurred(intensity: 0.8)
    }

    func keyDown() {
        light.impactOccurred(intensity: 0.8)
        play(keySound)
    }

    func keyUp() {
        light.impactOccurred(intensity: 0.35)
    }

    func shutter() {
        heavy.impactOccurred(intensity: 1)
    }

    private func play(_ sound: SystemSoundID) {
        if sound != 0 { AudioServicesPlaySystemSound(sound) }
    }

    private static func sound(named name: String, _ data: Data) -> SystemSoundID {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cami-\(name).wav")
        var id: SystemSoundID = 0
        guard (try? data.write(to: url)) != nil else { return 0 }
        AudioServicesCreateSystemSoundID(url as CFURL, &id)
        return id
    }
}

/// Maakt korte, uitdovende klikken als 16-bits mono WAV.
enum ClickSound {
    static func wav(frequency: Double, duration: Double, volume: Double, rate: Int = 44_100) -> Data {
        let count = Int(duration * Double(rate))
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + count * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(count * 2))
        for i in 0..<count {
            let progress = Double(i) / Double(count)
            let tone = sin(2 * .pi * frequency * Double(i) / Double(rate))
            let sample = (tone * 0.6 + Double.random(in: -0.4...0.4)) * pow(1 - progress, 4) * volume
            append(Int16(sample * Double(Int16.max)))
        }
        return data
    }
}
