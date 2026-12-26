import SwiftUI

/// Rekenwerk van het wiel: een cilinder waarvan je de voorkant ziet.
struct WheelGeometry {
    static let steps = 60
    /// Hoek tussen twee ribbels.
    static let pitch = Double.pi / 52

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
    /// Aantal delen tussen twee waarden, bijvoorbeeld derde stops.
    var divisions = 3
    /// Ruimte rechts boven het wiel die vrij blijft voor een knop.
    var clearTrailing: CGFloat = 0
    let isActive: Bool
    let onChange: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStart: Double?
    @State private var current = 0.0
    @State private var spin: Task<Void, Never>?

    var body: some View {
        GeometryReader { proxy in
            let geometry = WheelGeometry(radius: proxy.size.width * 0.57)
            wheel(geometry)
                .contentShape(.rect)
                .gesture(drag(geometry))
        }
        .frame(height: 66)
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

    /// Boven de schaal op de behuizing, onder het rubberen wiel dat eruit steekt.
    private func wheel(_ geometry: WheelGeometry) -> some View {
        Canvas { context, size in
            let middle = size.width / 2, scaleHeight: CGFloat = 28
            let last = Double(WheelGeometry.steps)

            let clearFrom = clearTrailing > 0 ? size.width - clearTrailing : .infinity
            for (mark, next) in zip(marks, marks.dropFirst()) {
                for part in 1..<max(divisions, 2) {
                    let spot = mark.position + (next.position - mark.position) * Double(part) / Double(divisions)
                    guard let place = geometry.offset(of: spot, position: position), middle + place.x < clearFrom else { continue }
                    context.fill(Path(CGRect(x: middle + place.x - 0.5, y: 21, width: 1, height: 4)),
                                 with: .color(.ink.opacity(fade(place.facing) * 0.6)))
                }
            }
            for mark in marks {
                // Een waarde staat er helemaal of helemaal niet, met plaats voor de tekstbreedte.
                guard let place = geometry.offset(of: mark.position, position: position),
                      middle + place.x < clearFrom - 18 else { continue }
                let color = Color.ink.opacity(fade(place.facing))
                context.fill(Path(CGRect(x: middle + place.x - 0.5, y: 18, width: 1, height: 7)), with: .color(color))
                context.draw(Text(mark.text).font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(color),
                             at: CGPoint(x: middle + place.x, y: 8))
            }
            context.fill(Path(CGRect(x: middle - 1, y: 16, width: 2, height: 12)),
                         with: .color(isActive ? .accent : .ink))

            let drum = CGRect(x: 0, y: scaleHeight, width: size.width, height: size.height - scaleHeight)
            context.fill(Path(drum), with: .color(.black))
            // Fijne ribbels, vier per stap. Licht op de linkerflank geeft het reliëf.
            let ridges = 4, reach = Int(Double.pi / 2 / WheelGeometry.pitch) * ridges
            let center = position * last * Double(ridges)
            for ridge in (Int(center) - reach)...(Int(center) + reach) {
                guard let place = geometry.offset(of: Double(ridge) / Double(ridges) / last, position: position) else { continue }
                let width = geometry.radius * WheelGeometry.pitch / Double(ridges) * place.facing
                let x = middle + place.x - width / 2
                guard x > -width, x < size.width else { continue }
                let rect = CGRect(x: x, y: drum.minY + 2, width: width, height: drum.height - 4)
                context.fill(Path(rect), with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(white: 0.4 * place.facing), location: 0),
                        .init(color: Color(white: 0.22 * place.facing), location: 0.35),
                        .init(color: Color(white: 0.05), location: 0.7),
                        .init(color: Color(white: 0.02), location: 1),
                    ]), startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
            }
            context.fill(Path(drum), with: .linearGradient(
                Gradient(stops: [
                    .init(color: .black.opacity(0.7), location: 0),
                    .init(color: .clear, location: 0.3),
                    .init(color: .clear, location: 0.6),
                    .init(color: .black.opacity(0.75), location: 1),
                ]), startPoint: CGPoint(x: 0, y: drum.minY), endPoint: CGPoint(x: 0, y: drum.maxY)))
        }
    }

    private func fade(_ facing: Double) -> Double { max(0, min(1, (facing - 0.5) * 2.4)) }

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
