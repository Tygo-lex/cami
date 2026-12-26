import CoreMotion
import Observation

/// Stand van de iPhone: voor de waterpas, meedraaiende knoppen en het wachten op een rustige hand.
@MainActor
@Observable
final class Attitude {
    /// Scheefstand in graden ten opzichte van de dichtstbijzijnde rechte stand, nil als de iPhone plat ligt.
    private(set) var tilt: Double?
    /// Hoek waarmee knoppen rechtop blijven: 0, 90, 180 of -90.
    private(set) var upright = 0.0

    @ObservationIgnored private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let gravity = data?.gravity else { return }
            MainActor.assumeIsolated { self?.update(x: gravity.x, y: gravity.y, z: gravity.z) }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }

    private func update(x: Double, y: Double, z: Double) {
        let next = Self.read(x: x, y: y, z: z, upright: upright)
        // Alleen melden bij een zichtbaar verschil, anders tekent het scherm doorlopend opnieuw.
        if next.tilt != tilt { tilt = next.tilt }
        if next.upright != upright { upright = next.upright }
    }

    nonisolated static func read(x: Double, y: Double, z: Double, upright: Double) -> (tilt: Double?, upright: Double) {
        guard abs(z) < 0.85 else { return (nil, upright) }
        let roll = atan2(x, -y) * 180 / .pi
        let quarter = (roll / 90).rounded() * 90
        let tilt = ((roll - quarter) * 2).rounded() / 2
        // Pas omslaan als de iPhone duidelijk in de nieuwe stand ligt.
        let target = quarter == -180 ? 180 : -quarter
        return (tilt, abs(tilt) < 30 ? target : upright)
    }

    /// Wacht tot de iPhone vrijwel stil ligt, met een bovengrens zodat de opname altijd doorgaat.
    func waitUntilSteady(upTo limit: Duration = .seconds(1.5)) async {
        guard motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.01
        defer { motion.deviceMotionUpdateInterval = 1.0 / 20 }
        let clock = ContinuousClock(), deadline = clock.now + limit
        var calm = 0
        // Tien rustige metingen na elkaar, onder 0,03 radiaal per seconde.
        while clock.now < deadline, calm < 10, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(15))
            guard let rate = motion.deviceMotion?.rotationRate else { continue }
            let speed = (rate.x * rate.x + rate.y * rate.y + rate.z * rate.z).squareRoot()
            calm = speed < 0.03 ? calm + 1 : 0
        }
    }
}
