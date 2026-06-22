import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation

// 헤드리스(CoreGraphics)로 1024x1024 앱 아이콘 PNG 생성
let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size,
                          bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    exit(1)
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let radius: CGFloat = 230
let bgPath = CGPath(roundedRect: rect.insetBy(dx: 60, dy: 60), cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.addPath(bgPath)
ctx.clip()

let colors = [CGColor(red: 0.27, green: 0.56, blue: 0.99, alpha: 1),
              CGColor(red: 0.13, green: 0.42, blue: 0.93, alpha: 1)] as CFArray
if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
}

let center = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
let ringR: CGFloat = 250
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.setLineWidth(46)
ctx.addArc(center: center, radius: ringR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()

ctx.setFillColor(CGColor(red: 0.96, green: 0.26, blue: 0.29, alpha: 1))
ctx.addArc(center: center, radius: 150, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.fillPath()

guard let image = ctx.makeImage() else { exit(1) }
let outURL = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png")
guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    exit(1)
}
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
