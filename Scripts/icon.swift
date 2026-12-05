import Foundation
import CoreGraphics
import ImageIO

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let color = CGColorSpace(name: CGColorSpace.sRGB)!
let art = CGImageSourceCreateWithURL(source as CFURL, nil)!
let icon = CGImageSourceCreateImageAtIndex(art, 0, nil)!
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                        bytesPerRow: 4096, space: color, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(red: 0.96, green: 0.88, blue: 0.73, alpha: 1)
context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
context.interpolationQuality = .high
context.draw(icon, in: CGRect(x: -68, y: -68, width: 1160, height: 1160))
let output = CGImageDestinationCreateWithURL(destination as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(output, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(output))
