#if targetEnvironment(simulator)
import CoreImage
import Foundation

/// De simulator heeft geen camera. Dit berekende landschap staat daarvoor in de plaats.
enum DemoScene {
    static func data() -> Data? {
        Bundle.main.url(forResource: "demo", withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
    }

    static func image() -> CIImage? { data().flatMap { CIImage(data: $0) } }
}
#endif
