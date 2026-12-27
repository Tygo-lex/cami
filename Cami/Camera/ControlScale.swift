import Foundation

/// Vertaalt een positie op de liniaal (0...1) naar een camerawaarde en terug.
struct ControlScale: Equatable {
    var range: ClosedRange<Double>
    var logarithmic = false

    func value(at position: Double) -> Double {
        let p = min(max(position, 0), 1)
        let low = range.lowerBound, high = range.upperBound
        guard high > low else { return low }
        return logarithmic ? low * pow(high / low, p) : low + (high - low) * p
    }

    func position(of value: Double) -> Double {
        let low = range.lowerBound, high = range.upperBound
        guard high > low else { return 0 }
        let v = min(max(value, low), high)
        return logarithmic ? log(v / low) / log(high / low) : (v - low) / (high - low)
    }
}

enum CameraControl: String, CaseIterable, Identifiable {
    case bias, iso, shutter, focus, whiteBalance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bias: "Licht"
        case .iso: "ISO"
        case .shutter: "Sluiter"
        case .focus: "Focus"
        case .whiteBalance: "Wit"
        }
    }

    /// Waarden in derde stops, zoals op elke camera.
    private static let isoSteps: [Double] = [25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800,
                                             1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800,
                                             16000, 20000, 25600]
    private static let shutterSteps: [Double] = [32000, 25600, 20000, 16000, 12800, 10000, 8000, 6400, 5000, 4000, 3200,
                                                 2500, 2000, 1600, 1250, 1000, 800, 640, 500, 400, 320, 250, 200, 160,
                                                 125, 100, 80, 60, 50, 40, 30, 25, 20, 15, 13, 10, 8, 6, 5, 4, 3]
        .map { 1 / $0 } + [0.4, 0.5, 0.6, 0.8, 1]

    /// Dichtstbijzijnde gangbare waarde.
    func nominal(_ value: Double) -> Double {
        func nearest(_ steps: [Double]) -> Double { steps.min { abs(log($0 / value)) < abs(log($1 / value)) }! }
        switch self {
        case .iso: return value > 0 ? nearest(Self.isoSteps) : value
        case .shutter: return value > 0 ? nearest(Self.shutterSteps) : value
        case .bias: return (value * 3).rounded() / 3
        case .focus, .whiteBalance: return value
        }
    }

    func label(for exact: Double) -> String {
        // Lichtcorrectie toont tienden, dus ook de stand tussen twee stops.
        let value = self == .bias ? exact : nominal(exact)
        switch self {
        case .bias:
            let rounded = (value * 10).rounded() / 10
            if rounded == 0 { return "0" }
            return (rounded > 0 ? "+" : "-") + String(format: "%.1f", abs(rounded)).replacingOccurrences(of: ".", with: ",")
        case .iso:
            return String(Int(value.rounded()))
        case .shutter:
            guard value > 0 else { return "0 s" }
            if value >= 0.4 {
                return String(format: "%.1f s", value).replacingOccurrences(of: ".", with: ",")
            }
            return "1/\(Int((1 / value).rounded()))"
        case .focus:
            return "\(Int((value * 100).rounded()))%"
        case .whiteBalance:
            return "\(Int((value / 50).rounded()) * 50)"
        }
    }
}

extension CameraControl {
    /// Streepjes tussen de waarden: derde stops, 5 procent of 200 kelvin.
    var divisions: Int {
        switch self {
        case .bias, .iso, .shutter: 3
        case .focus: 4
        case .whiteBalance: 5
        }
    }

    /// Schaal voor de draairing: 23 graden per stop.
    func track(on scale: ControlScale) -> DialTrack {
        let low = scale.range.lowerBound, high = scale.range.upperBound
        let steps: Double = switch self {
        case .bias: high - low
        case .iso, .shutter: log2(high / low)
        case .focus: 5
        case .whiteBalance: (high - low) / 1000
        }
        return DialTrack(sweep: 23 * steps, marks: marks(on: scale), divisions: divisions, notch: 23 / Double(divisions))
    }

    /// Gegraveerde waarden op de schaal.
    func marks(on scale: ControlScale) -> [DialMark] {
        let values: [Double] = switch self {
        case .bias: [-3, -2, -1, 0, 1, 2, 3]
        case .iso: [25, 50, 100, 200, 400, 800, 1600, 3200, 6400, 12800, 25600]
        case .shutter: [32000, 16000, 8000, 4000, 2000, 1000, 500, 250, 125, 60, 30, 15, 8, 4, 2, 1].map { 1 / $0 }
        case .focus: [0, 0.2, 0.4, 0.6, 0.8, 1]
        case .whiteBalance: [3000, 4000, 5000, 6000, 7000, 8000, 9000]
        }
        return values.filter(scale.range.contains).map {
            DialMark(position: scale.position(of: $0), text: label(for: $0))
        }
    }
}

/// Bereiken en mogelijkheden van de actieve lens.
struct LensCapabilities: Equatable {
    var scales: [CameraControl: ControlScale] = [:]
    var supportsRAW = false
    /// Flits bij foto's, lamp bij het filmen.
    var supportsFlash = false
    var supports4K = false
}

/// Waarden die de camera op dit moment gebruikt.
struct CameraReading: Equatable {
    var values: [CameraControl: Double] = [:]
}

enum PreviewPoint {
    /// Zet een punt in het staande zoekerbeeld (0...1) om naar sensorcoördinaten.
    static func devicePoint(x: Double, y: Double, mirrored: Bool) -> CGPoint {
        CGPoint(x: y, y: mirrored ? x : 1 - x)
    }
}
