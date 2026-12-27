import SwiftUI

/// Gegraveerde waarde op de schaal.
struct DialMark: Equatable {
    /// Plek op de schaal, 0...1.
    let position: Double
    let text: String
}

/// Schaal rond de draairing.
struct DialTrack: Equatable {
    /// Hoek van het begin tot het eind van de schaal, in graden.
    var sweep: Double
    var marks: [DialMark]
    /// Aantal delen tussen twee waarden, bijvoorbeeld derde stops.
    var divisions = 1
    /// Hoek tussen twee voelbare klikken.
    var notch: Double
    /// Springt na het loslaten naar de dichtstbijzijnde klik.
    var snaps = false

    /// Losse keuzes, zoals de stijlen.
    static func choices(_ names: [String]) -> DialTrack {
        let step = 34.0, last = max(names.count - 1, 1)
        return DialTrack(sweep: step * Double(last), marks: names.enumerated().map {
            DialMark(position: Double($0.offset) / Double(last), text: $0.element.count > 9 ? $0.element.prefix(8) + "…" : $0.element)
        }, notch: step, snaps: true)
    }

    func detent(at turn: Double) -> Int { Int((turn / notch).rounded()) }

    /// Kortste draaiing van `start` naar `end` rond het middelpunt, in graden met de klok mee.
    static func rotation(from start: CGPoint, to end: CGPoint, around center: CGPoint) -> Double {
        let a = atan2(start.y - center.y, start.x - center.x), b = atan2(end.y - center.y, end.x - center.x)
        var delta = b - a
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        return delta * 180 / .pi
    }
}

/// Draairing met een schaal erboven en iets in het midden: de ontspanknop of een afleesvenster.
struct Dial<Center: View>: View {
    let track: DialTrack
    /// Huidige plek op de schaal, 0...1.
    let position: Double
    let label: String
    let valueText: String
    let diameter: CGFloat
    var press = 0.0
    var isCup = false
    let onTurn: (Double) -> Void
    @ViewBuilder let center: Center

    /// Ruimte boven de ring voor de gegraveerde waarden.
    static var scaleHeight: CGFloat { 32 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Hoek tijdens het draaien. Loopt voor op de waarde, zodat de ring je vinger exact volgt.
    @State private var live: Double?
    @State private var lastPoint: CGPoint?
    @State private var samples: [(time: Date, turn: Double)] = []
    @State private var spin: Task<Void, Never>?

    var body: some View {
        GeometryReader { proxy in
            let middle = CGPoint(x: proxy.size.width / 2, y: Self.scaleHeight + diameter / 2)
            ZStack {
                DialFace(turn: live ?? position * track.sweep, press: press, track: track, diameter: diameter, isCup: isCup)
                    .contentShape(Annulus(center: middle, outer: diameter / 2 + 30, inner: diameter * 0.31), eoFill: true)
                    .gesture(drag(around: middle))
                    .accessibilityElement()
                    .accessibilityIdentifier(isCup ? "bewerkring" : "ring")
                    .accessibilityLabel(label)
                    .accessibilityValue(valueText)
                    .accessibilityAdjustableAction { direction in
                        spin?.cancel()
                        let step = track.snaps ? track.notch : track.notch * 2
                        turn(to: position * track.sweep + (direction == .increment ? step : -step))
                        live = nil
                    }
                center
                    .frame(width: diameter * 0.6, height: diameter * 0.6)
                    .position(middle)
            }
        }
        .frame(height: diameter + Self.scaleHeight)
        .onDisappear { spin?.cancel() }
        .onChange(of: track) {
            // Andere instelling gekozen: een ring die nog uitloopt mag die niet verdraaien.
            spin?.cancel()
            live = nil
            lastPoint = nil
        }
    }

    private func drag(around middle: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { drag in
                if lastPoint == nil {
                    spin?.cancel()
                    if live == nil { live = position * track.sweep }
                    samples = []
                    Tactile.shared.prepare()
                }
                // De schaal zit aan de ring vast: met de klok mee draaien schuift lagere waarden naar boven.
                let delta = DialTrack.rotation(from: lastPoint ?? drag.startLocation, to: drag.location, around: middle)
                lastPoint = drag.location
                turn(to: (live ?? 0) - delta)
                samples.append((drag.time, live ?? 0))
                samples.removeAll { drag.time.timeIntervalSince($0.time) > 0.1 }
            }
            .onEnded { drag in
                lastPoint = nil
                var speed = 0.0
                if let first = samples.first, let last = samples.last, last.time > first.time,
                   drag.time.timeIntervalSince(last.time) < 0.05 {
                    speed = (last.turn - first.turn) / last.time.timeIntervalSince(first.time)
                }
                release(speed: speed)
            }
    }

    /// Verdraait de ring en laat elke klik voelen. Geeft false terug bij de aanslag.
    @discardableResult
    private func turn(to target: Double) -> Bool {
        let next = min(max(target, 0), track.sweep), current = live ?? position * track.sweep
        let before = track.detent(at: current), after = track.detent(at: next)
        if next != target, current != next {
            Tactile.shared.wheelStop()
        } else if before != after {
            let passed = min(current, next)...max(current, next)
            Tactile.shared.notch(major: track.snaps || track.marks.contains { passed.contains($0.position * track.sweep) })
        }
        live = next
        if track.snaps {
            if before != after { onTurn(min(Double(after) * track.notch / track.sweep, 1)) }
        } else if next != current {
            onTurn(next / track.sweep)
        }
        return next == target
    }

    /// Laat de ring uitlopen en valt daarna in de klik.
    private func release(speed start: Double) {
        guard !reduceMotion, abs(start) > 60 else { return settle() }
        spin = Task { @MainActor in
            var speed = min(max(start, -900), 900)
            while abs(speed) > 25 {
                try? await Task.sleep(for: .milliseconds(8))
                if Task.isCancelled { return }
                if !turn(to: (live ?? 0) + speed * 0.008) { break }
                speed *= track.snaps ? 0.93 : 0.965
            }
            settle()
        }
    }

    private func settle() {
        guard track.snaps, let turn = live else {
            withAnimation(.easeOut(duration: 0.12)) { live = nil }
            return
        }
        withAnimation(.spring(duration: 0.22, bounce: 0.25)) { live = Double(track.detent(at: turn)) * track.notch }
        spin = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            if !Task.isCancelled { live = nil }
        }
    }
}

private struct Annulus: Shape {
    let center: CGPoint
    let outer: CGFloat
    let inner: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for radius in [outer, inner] {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        return path
    }
}

/// Tekent de ring en de schaal bij een bepaalde stand.
private struct DialFace: View, Animatable {
    var turn: Double
    var press: Double
    let track: DialTrack
    let diameter: CGFloat
    let isCup: Bool
    @Environment(\.displayScale) private var displayScale

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(turn, press) }
        set { (turn, press) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let side = diameter * 1.06
        Canvas { context, size in drawScale(context, size) }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .colorEffect(ShaderLibrary.ring(.float2(side, side), .float(displayScale), .float(-turn * .pi / 180),
                                                    .float(press), .float(isCup ? 1 : 0)))
                    .frame(width: side, height: side)
                    .offset(y: diameter * 0.03)
            }
    }

    private func drawScale(_ context: GraphicsContext, _ size: CGSize) {
        let radius = diameter / 2, reach = 64.0
        var context = context
        context.translateBy(x: size.width / 2, y: size.height - radius)

        func tick(at degrees: Double, length: CGFloat, opacity: Double) {
            let angle = degrees - turn
            guard abs(angle) < reach else { return }
            var copy = context
            copy.rotate(by: .degrees(angle))
            copy.fill(Path(CGRect(x: -0.5, y: -radius - 6 - length, width: 1, height: length)),
                      with: .color(.ivory.opacity(opacity * fade(angle))))
        }

        let places = track.marks.map { $0.position * track.sweep }
        for (from, to) in zip(places, places.dropFirst()) {
            for part in 1..<max(track.divisions, 1) {
                tick(at: from + (to - from) * Double(part) / Double(track.divisions), length: 4, opacity: 0.45)
            }
        }
        for (mark, place) in zip(track.marks, places) {
            tick(at: place, length: 7, opacity: 0.9)
            let angle = place - turn
            guard abs(angle) < reach else { continue }
            var copy = context
            copy.rotate(by: .degrees(angle))
            let isCurrent = abs(angle) < track.notch / 2
            copy.draw(Text(mark.text).font(.system(size: 12, weight: isCurrent ? .bold : .medium)).monospacedDigit()
                        .foregroundStyle(Color.ivory.opacity(isCurrent ? 1 : 0.75 * fade(angle))),
                      at: CGPoint(x: 0, y: -radius - 22))
        }
        // Vaste streep op de behuizing: hier lees je af.
        context.fill(Path(roundedRect: CGRect(x: -1.5, y: -radius - 14, width: 3, height: 11), cornerRadius: 1.5),
                     with: .color(.signal))
    }

    private func fade(_ angle: Double) -> Double { max(0, 1 - pow(abs(angle) / 64, 2)) }
}

/// De ontspanknop midden in de ring. De ring tekent hem, deze knop vangt de vinger op.
struct ShutterKey: View {
    @Binding var press: Double
    let isStop: Bool
    var isFilm = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear.overlay {
                if isStop || isFilm {
                    RoundedRectangle(cornerRadius: isStop ? 5 : 13).fill(Color.signal).frame(width: 26, height: 26)
                        .animation(.snappy(duration: 0.2), value: isStop)
                }
            }
        }
        .buttonStyle(KeyTravel(press: $press))
    }

    private struct KeyTravel: ButtonStyle {
        @Binding var press: Double

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .contentShape(.circle)
                .onChange(of: configuration.isPressed) { _, pressed in
                    withAnimation(pressed ? .easeOut(duration: 0.06) : .spring(duration: 0.25, bounce: 0.35)) {
                        press = pressed ? 1 : 0
                    }
                    if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
                }
        }
    }
}
