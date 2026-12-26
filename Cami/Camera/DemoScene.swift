#if targetEnvironment(simulator)
import UIKit
import CoreImage

enum DemoScene {
    /// Getekend landschap met kleurvlakken om stijlen op te beoordelen.
    static func image() -> CIImage? { CIImage(image: picture()) }

    static func data() -> Data? { picture().jpegData(compressionQuality: 0.95) }

    private static func picture() -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            let sky = [UIColor(red: 0.36, green: 0.6, blue: 0.82, alpha: 1).cgColor,
                       UIColor(red: 0.97, green: 0.83, blue: 0.66, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky, locations: nil)!
            c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 800), options: .drawsAfterEndLocation)
            UIColor(red: 1, green: 0.94, blue: 0.78, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 600, y: 330, width: 130, height: 130))

            func hill(_ y: CGFloat, _ lift: CGFloat, _ color: UIColor) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: y))
                path.addCurve(to: CGPoint(x: 900, y: y - lift / 3),
                              controlPoint1: CGPoint(x: 300, y: y - lift), controlPoint2: CGPoint(x: 560, y: y + lift))
                path.addLine(to: CGPoint(x: 900, y: 1200))
                path.addLine(to: CGPoint(x: 0, y: 1200))
                path.close()
                color.setFill()
                path.fill()
            }
            hill(700, 170, UIColor(red: 0.42, green: 0.55, blue: 0.56, alpha: 1))
            hill(820, -130, UIColor(red: 0.33, green: 0.5, blue: 0.27, alpha: 1))
            hill(980, 120, UIColor(red: 0.2, green: 0.33, blue: 0.18, alpha: 1))

            UIColor(red: 0.93, green: 0.88, blue: 0.79, alpha: 1).setFill()
            c.fill(CGRect(x: 200, y: 710, width: 190, height: 130))
            UIColor(red: 0.72, green: 0.24, blue: 0.16, alpha: 1).setFill()
            c.move(to: CGPoint(x: 175, y: 715))
            c.addLine(to: CGPoint(x: 295, y: 620))
            c.addLine(to: CGPoint(x: 415, y: 715))
            c.fillPath()
        }
    }
}
#endif
