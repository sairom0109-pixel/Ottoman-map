// Hükümdar portreleri: kamu malı/özgür lisanslı görsellerden yüzü bulup kare kırpar, ortak sepya tonla kaydeder.
// Kullanım: swiftc -O tools/make_portraits.swift -o /tmp/mp && /tmp/mp <ham klasör> Portraits
import AppKit
import CoreImage
import Vision

let input = CommandLine.arguments[1], output = CommandLine.arguments[2]
let side = 256
let context = CIContext()
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
for file in try FileManager.default.contentsOfDirectory(atPath: input).sorted() where file.hasSuffix(".jpg") || file.hasSuffix(".png") {
    let url = URL(fileURLWithPath: input + "/" + file)
    guard let source = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { print(file, "okunamadı"); continue }
    let extent = source.extent
    let request = VNDetectFaceRectanglesRequest()
    try VNImageRequestHandler(ciImage: source).perform([request])
    let face = (request.results ?? []).max { $0.boundingBox.width < $1.boundingBox.width }
    var crop: CGRect
    if let face {
        let box = VNImageRectForNormalizedRect(face.boundingBox, Int(extent.width), Int(extent.height))
        let size = min(max(box.height * 2.5, box.width * 2.5), min(extent.width, extent.height))
        // Yüz karenin üst-ortasında: altta omuz ve nişanlar görünür.
        crop = CGRect(x: box.midX - size / 2, y: box.midY - size * 0.6, width: size, height: size)
    } else {
        let size = min(extent.width, extent.height)
        crop = CGRect(x: extent.midX - size / 2, y: extent.maxY - size, width: size, height: size)
    }
    crop.origin.x = min(max(crop.minX, extent.minX), extent.maxX - crop.width)
    crop.origin.y = min(max(crop.minY, extent.minY), extent.maxY - crop.height)
    let toned = source.cropped(to: crop)
        .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.08])
        .applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.55])
    let scale = CGFloat(side) / crop.width
    let square = CGRect(x: 0, y: 0, width: side, height: side)
    let final = toned.transformed(by: CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -crop.minX, y: -crop.minY))
        .clampedToExtent().cropped(to: square)
    guard let cg = context.createCGImage(final, from: CGRect(x: 0, y: 0, width: side, height: side)) else { print(file, "çizilemedi", crop, extent); continue }
    let rep = NSBitmapImageRep(cgImage: cg)
    let name = (file as NSString).deletingPathExtension + ".jpg"
    try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])!.write(to: URL(fileURLWithPath: output + "/" + name))
    print(name, face == nil ? "yüz yok" : "yüz")
}
