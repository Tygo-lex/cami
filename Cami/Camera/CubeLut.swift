import CoreImage
import CoreImage.CIFilterBuiltins

enum CubeError: LocalizedError, Equatable {
    case unreadable, oneDimensional, badSize, wrongCount, badDomain

    var errorDescription: String? {
        switch self {
        case .unreadable: "Dit is geen leesbaar .cube-bestand."
        case .oneDimensional: "Dit is een 1D-LUT. Cami ondersteunt alleen 3D-LUT's."
        case .badSize: "De LUT heeft een formaat dat Cami niet ondersteunt (2 tot en met 129)."
        case .wrongCount: "Het aantal waarden in de LUT klopt niet met het opgegeven formaat."
        case .badDomain: "Het invoerbereik van de LUT klopt niet."
        }
    }
}

/// Een 3D-LUT uit een .cube-bestand, klaar voor Core Image.
struct CubeLut {
    let title: String?
    let size: Int
    /// RGBA als Float32, rood loopt het snelst.
    let data: Data

    /// Core Image rekent met kubussen tot deze ribbe.
    static let maxSize = 64

    init(contentsOf url: URL) throws {
        try self.init(Data(contentsOf: url))
    }

    init(_ file: Data) throws {
        var title: String?
        var size: Int?
        var low = [Float](repeating: 0, count: 3), high = [Float](repeating: 1, count: 3)
        var values: [Float] = []

        for bytes in file.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            guard let first = bytes.first(where: { $0 != 32 && $0 != 9 }), first != UInt8(ascii: "#") else { continue }
            let line = String(decoding: bytes, as: UTF8.self)
            let isNumber = (48...57).contains(first) || first == 45 || first == 43 || first == 46
            if isNumber {
                guard size != nil else { throw CubeError.unreadable }
                values.append(contentsOf: try Self.triple(line))
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace)
            switch parts[0].uppercased().replacingOccurrences(of: "\u{FEFF}", with: "") {
            case "TITLE":
                title = line.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first.map(String.init)
            case "LUT_3D_SIZE":
                guard parts.count > 1, let n = Int(parts[1]), (2...129).contains(n) else { throw CubeError.badSize }
                size = n
                values.reserveCapacity(n * n * n * 3)
            case "LUT_1D_SIZE":
                throw CubeError.oneDimensional
            case "DOMAIN_MIN":
                low = try Self.triple(parts.dropFirst().joined(separator: " "))
            case "DOMAIN_MAX":
                high = try Self.triple(parts.dropFirst().joined(separator: " "))
            case "LUT_3D_INPUT_RANGE":
                guard parts.count == 3, let a = Float(parts[1]), let b = Float(parts[2]) else { throw CubeError.badDomain }
                low = [a, a, a]
                high = [b, b, b]
            default:
                continue
            }
        }

        guard let size else { throw CubeError.unreadable }
        guard values.count == size * size * size * 3 else { throw CubeError.wrongCount }
        guard zip(low, high).allSatisfy({ $0 < $1 }) else { throw CubeError.badDomain }

        self.title = title
        let isPlain = low == [0, 0, 0] && high == [1, 1, 1] && size <= Self.maxSize
        if isPlain {
            self.size = size
            data = Self.pack(values)
        } else {
            let target = min(size, Self.maxSize)
            self.size = target
            data = Self.pack(Self.resample(values, from: size, to: target, low: low, high: high))
        }
    }

    /// Dezelfde kromme voor elk kanaal.
    init(size: Int, curve: (Double) -> Double) {
        let axis = (0..<size).map { Float(curve(Double($0) / Double(size - 1))) }
        var rgb = [Float]()
        rgb.reserveCapacity(size * size * size * 3)
        for b in axis { for g in axis { for r in axis { rgb.append(r); rgb.append(g); rgb.append(b) } } }
        title = nil
        self.size = size
        data = Self.pack(rgb)
    }

    private static func triple(_ text: String) throws -> [Float] {
        let result: [Float]? = text.withCString { start in
            var cursor = UnsafePointer(start)
            var numbers: [Float] = []
            for _ in 0..<3 {
                var end: UnsafeMutablePointer<CChar>?
                let value = strtof(cursor, &end)
                guard let end, UnsafePointer(end) != cursor, value.isFinite else { return nil }
                numbers.append(value)
                cursor = UnsafePointer(end)
            }
            return numbers
        }
        guard let result else { throw CubeError.unreadable }
        return result
    }

    private static func pack(_ rgb: [Float]) -> Data {
        var rgba = [Float]()
        rgba.reserveCapacity(rgb.count / 3 * 4)
        for i in stride(from: 0, to: rgb.count, by: 3) {
            rgba.append(rgb[i])
            rgba.append(rgb[i + 1])
            rgba.append(rgb[i + 2])
            rgba.append(1)
        }
        return rgba.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Zet een afwijkend bereik of een te grote kubus trilineair om naar 0...1.
    private static func resample(_ source: [Float], from n: Int, to m: Int, low: [Float], high: [Float]) -> [Float] {
        let axes: [[(Int, Float)]] = (0..<3).map { axis in
            (0..<m).map { i in
                let input = Float(i) / Float(m - 1)
                let place = min(max((input - low[axis]) / (high[axis] - low[axis]), 0), 1) * Float(n - 1)
                let base = min(Int(place), n - 2)
                return (base, place - Float(base))
            }
        }
        var result = [Float]()
        result.reserveCapacity(m * m * m * 3)
        for (b, bt) in axes[2] {
            for (g, gt) in axes[1] {
                for (r, rt) in axes[0] {
                    for channel in 0..<3 {
                        var sum: Float = 0
                        for corner in 0..<8 {
                            let dr = corner & 1, dg = (corner >> 1) & 1, db = corner >> 2
                            let weight = (dr == 1 ? rt : 1 - rt) * (dg == 1 ? gt : 1 - gt) * (db == 1 ? bt : 1 - bt)
                            sum += weight * source[(((b + db) * n + g + dg) * n + r + dr) * 3 + channel]
                        }
                        result.append(sum)
                    }
                }
            }
        }
        return result
    }

    func apply(to image: CIImage) -> CIImage {
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = Float(size)
        cube.cubeData = data
        cube.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return cube.outputImage ?? image
    }
}
