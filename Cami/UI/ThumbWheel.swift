import SwiftUI

/// Rekenwerk van het wiel: een cilinder waarvan je de voorkant ziet.
struct WheelGeometry {
    static let steps = 60
    /// Hoek tussen twee ribbels.
    static let pitch = Double.pi / 26

    let radius: Double

    /// Afstand die je vinger aflegt van het begin tot het eind van de schaal.
    var travel: Double { Double(Self.steps) * Self.pitch * radius }

    /// Horizontale plek ten opzichte van het midden, of nil als de ribbel achterop zit.
    func offset(ofStep step: Int, position: Double) -> (x: Double, facing: Double)? {
        offset(of: Double(step) / Double(Self.steps), position: position)
    }

    func offset(of place: Double, position: Double) -> (x: Double, facing: Double)? {
        let angle = (place - position) * Double(Self.steps) * Self.pitch
        guard abs(angle) < .pi / 2 else { return nil }
        return (radius * sin(angle), cos(angle))
    }

    static func notch(at position: Double) -> Int { Int((position * Double(steps)).rounded()) }
}

/// Gegraveerde waarde op het wiel.
struct WheelMark: Equatable {
    let position: Double
    let text: String
}

/// Geribbeld duimwiel met massa: het loopt uit na een veeg en stoot aan het eind van de schaal.
struct ThumbWheel: View {
    let label: String
    let valueText: String
    let position: Double
    let marks: [WheelMark]
    let isActive: Bool
    let onChange: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStart: Double?
    @State private var current = 0.0
    @State private var spin: Task<Void, Never>?

    var body: some View {
        GeometryReader { proxy in
            let geometry = WheelGeometry(radius: proxy.size.width / 2)
            wheel(geometry)
                .contentShape(.rect)
                .gesture(drag(geometry))
        }
        .frame(height: 62)
        .onDisappear { spin?.cancel() }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            spin?.cancel()
            current = position
            move(to: position + (direction == .increment ? 0.05 : -0.05))
        }
    }

    private func wheel(_ geometry: WheelGeometry) -> some View {
        ZStack {
            Canvas { context, size in
                let middle = size.width / 2
                let band: CGFloat = 26
                let full = CGRect(origin: .zero, size: size)
                context.fill(Path(full), with: .color(.wheelBand))

                for step in -26...(WheelGeometry.steps + 26) {
                    guard let place = geometry.offset(ofStep: step, position: position) else { continue }
                    let width = max(0.6, geometry.radius * WheelGeometry.pitch * 0.62 * place.facing)
                    let ridge = CGRect(x: middle + place.x - width / 2, y: band, width: width, height: size.height - band)
                    // Licht op de linkerflank, schaduw rechts: zo leest elke ribbel als reliëf.
                    context.fill(Path(ridge), with: .linearGradient(
                        Gradient(colors: [.wheelLight, .wheelDark]),
                        startPoint: CGPoint(x: ridge.minX, y: 0), endPoint: CGPoint(x: ridge.maxX, y: 0)))
                }
                for mark in marks {
                    guard let place = geometry.offset(of: mark.position, position: position), place.facing > 0.2 else { continue }
                    var copy = context
                    copy.translateBy(x: middle + place.x, y: band / 2)
                    copy.scaleBy(x: place.facing, y: 1)
                    copy.draw(Text(mark.text).font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Color.chalk),
                              at: .zero)
                }
                // Kromming van de cilinder.
                context.fill(Path(full), with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .black.opacity(0.85), location: 0),
                        .init(color: .black.opacity(0.2), location: 0.22),
                        .init(color: .clear, location: 0.5),
                        .init(color: .black.opacity(0.2), location: 0.78),
                        .init(color: .black.opacity(0.85), location: 1),
                    ]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
            .clipShape(.rect(cornerRadius: 8))

            // Vaste wijzer, onder de waarde.
            Rectangle()
                .fill(isActive ? Color.tangerine : .chalk)
                .frame(width: 2)
                .padding(.top, 24)
        }
    }

    private func drag(_ geometry: WheelGeometry) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { drag in
                if dragStart == nil {
                    spin?.cancel()
                    current = position
                    dragStart = position
                    Tactile.shared.prepare()
                }
                move(to: (dragStart ?? position) - drag.translation.width / geometry.travel)
            }
            .onEnded { drag in
                dragStart = nil
                coast(velocity: -drag.velocity.width / geometry.travel)
            }
    }

    /// Verplaatst het wiel en laat elke gepasseerde ribbel voelen. Geeft false terug bij de aanslag.
    @discardableResult
    private func move(to target: Double) -> Bool {
        let next = min(max(target, 0), 1)
        let before = WheelGeometry.notch(at: current), after = WheelGeometry.notch(at: next)
        let hitStop = next != target && current != next
        if hitStop {
            Tactile.shared.wheelStop()
        } else if before != after {
            Tactile.shared.notch(major: marks.contains { (min(current, next)...max(current, next)).contains($0.position) })
        }
        if next != current {
            current = next
            onChange(next)
        }
        return next == target
    }

    private func coast(velocity: Double) {
        guard !reduceMotion, abs(velocity) > 0.15 else { return }
        spin = Task { @MainActor in
            var speed = min(max(velocity, -3), 3)
            while abs(speed) > 0.02 {
                try? await Task.sleep(for: .milliseconds(16))
                if Task.isCancelled || !move(to: current + speed * 0.016) { return }
                speed *= 0.93
            }
        }
    }
}
