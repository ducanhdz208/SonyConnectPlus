// Usage: swift Tools/recolor-silver.swift <black render.png> <out.png> [lift, default 0.40; 0.46 was used for the XM5]

// Turns the black WH-1000XM5 render into the Platinum Silver (white) one: a monotonic tone curve lifts the dark
// plastic to warm off-white while keeping the shading, and strongly coloured pixels (the red mark) are kept.
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let input = NSImage(contentsOfFile: args[1])!
var rect = NSRect(origin: .zero, size: input.size)
let cg = input.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
let width = cg.width, height = cg.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

let lift = Double(args.count > 3 ? args[3] : "0.40")!
let tint = (1.0, 0.975, 0.935)
for i in stride(from: 0, to: pixels.count, by: 4) {
    let a = Double(pixels[i + 3]) / 255
    guard a > 0 else { continue }
    let r = Double(pixels[i]) / 255 / a, g = Double(pixels[i + 1]) / 255 / a, b = Double(pixels[i + 2]) / 255 / a
    let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
    let mapped = 1 - lift * pow(1 - min(max(l, 0), 1), 3)
    var out = [mapped * tint.0 * 0.97, mapped * tint.1 * 0.97, mapped * tint.2 * 0.97]
    // The gold logo becomes a darker champagne, as printed on the silver model; edge pixels blend by how gold they are.
    let gold = min(max((r - b - 0.06) / 0.2, 0), 1) * (r > g + 0.25 ? 0 : 1)
    let bronze = [0.80, 0.66, 0.38].map { $0 * (0.85 + 0.3 * l) }
    out = zip(out, bronze).map { $0 * (1 - gold) + $1 * gold }
    // The red mark stays red.
    let red = min(max((r - max(g, b) - 0.15) / 0.2, 0), 1)
    out = zip(out, [r, g, b]).map { $0 * (1 - red) + $1 * red }
    let bytes = out.map { UInt8(min(max($0, 0), 1) * a * 255) }
    pixels[i] = bytes[0]; pixels[i + 1] = bytes[1]; pixels[i + 2] = bytes[2]
}
let outImage = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: outImage)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote", args[2], width, height)
