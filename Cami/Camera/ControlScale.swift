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
        case .focus: "Scherpte"
        case .whiteBalance: "Kleur"
        }
    }

    func label(for value: Double) -> String {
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
            return "\(Int((value / 50).rounded()) * 50) K"
        }
    }
}

/// Bereiken en mogelijkheden van de actieve lens.
struct LensCapabilities: Equatable {
    var scales: [CameraControl: ControlScale] = [:]
    var supportsRAW = false
    var supportsFlash = false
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
