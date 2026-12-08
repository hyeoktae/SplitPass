// Usage: swift make-icon.swift <source.png> <out.png>
// Crops the generated squircle out of its white backdrop and re-masks it on Apple's 1024 grid (824px body, transparent margin).
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("bad input") }
let w = cg.width, h = cg.height
let ctx0 = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx0.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
let px = ctx0.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
func isBackdrop(_ x: Int, _ y: Int) -> Bool {
    let i = (y * w + x) * 4
    let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
    return max(r, g, b) - min(r, g, b) < 40   // white/grey backdrop and its shadow; the body is saturated blue-violet
}
// bbox of the icon body along the centre lines (corners are rounded, so scan the middle row/column)
var minX = 0, maxX = w - 1, minY = 0, maxY = h - 1
while minX < w / 2 && isBackdrop(minX, h / 2) { minX += 1 }
while maxX > w / 2 && isBackdrop(maxX, h / 2) { maxX -= 1 }
while minY < h / 2 && isBackdrop(w / 2, minY) { minY += 1 }
while maxY > h / 2 && isBackdrop(w / 2, maxY) { maxY -= 1 }
let inset = 4   // drop the anti-aliased edge
let crop = cg.cropping(to: CGRect(x: minX + inset, y: minY + inset,
                                  width: maxX - minX - 2 * inset, height: maxY - minY - 2 * inset))!

let size = 1024, body = 824.0, margin = (Double(size) - body) / 2
let out = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: margin, y: margin, width: body, height: body)
out.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
out.addPath(CGPath(roundedRect: rect, cornerWidth: body * 0.225, cornerHeight: body * 0.225, transform: nil))
out.setFillColor(CGColor(gray: 0, alpha: 1))
out.fillPath()
out.setShadow(offset: .zero, blur: 0, color: nil)
out.addPath(CGPath(roundedRect: rect, cornerWidth: body * 0.225, cornerHeight: body * 0.225, transform: nil))
out.clip()
out.interpolationQuality = .high
out.draw(crop, in: rect)
let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("bbox x\(minX)-\(maxX) y\(minY)-\(maxY) -> \(args[2])")
