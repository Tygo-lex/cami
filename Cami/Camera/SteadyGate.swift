import CoreMotion

/// Wacht tot de iPhone vrijwel stil ligt, met een bovengrens zodat de opname altijd doorgaat.
@MainActor
final class SteadyGate {
    private let motion = CMMotionManager()

    func wait(upTo limit: Duration = .seconds(1.5)) async {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.01
        motion.startDeviceMotionUpdates()
        defer { motion.stopDeviceMotionUpdates() }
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
