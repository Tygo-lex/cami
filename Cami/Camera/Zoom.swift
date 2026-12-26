import Foundation

/// Rekent de zoom in de zoeker om naar een lens met digitale vergroting.
enum Zoom {
    /// Gangbare telelenzen. De gemeten beeldhoek wordt naar de dichtstbijzijnde afgerond.
    static func teleFactor(wide: Double, tele: Double) -> Double {
        guard wide > 0, tele > 0 else { return 2 }
        let ratio = tan(wide) / tan(tele)
        return [2, 2.5, 3, 4, 5, 8].min { abs($0 - ratio) < abs($1 - ratio) }!
    }

    static func lens(for zoom: Double, among lenses: [Lens], tele: Double) -> Lens {
        if zoom < 1, lenses.contains(.ultraWide) { return .ultraWide }
        if zoom >= tele - 0.001, lenses.contains(.tele) { return .tele }
        return lenses.contains(.wide) ? .wide : lenses.first ?? .wide
    }

    /// Knoppen onder in de zoeker.
    static func stops(lenses: [Lens], tele: Double) -> [Double] {
        var stops: [Double] = lenses.contains(.ultraWide) ? [0.5, 1, 2] : [1, 2]
        if lenses.contains(.tele), tele > 2 { stops.append(tele) }
        return stops
    }

    static func range(lenses: [Lens], tele: Double) -> ClosedRange<Double> {
        (lenses.contains(.ultraWide) ? 0.5 : 1)...(lenses.contains(.tele) ? max(10, tele * 3) : 8)
    }

    static func label(_ zoom: Double) -> String {
        let rounded = (zoom * 10).rounded() / 10
        return (rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded))
            .replacingOccurrences(of: ".", with: ",")
    }
}
