import AppKit
import ImageIO

// Run from the repository root. Keep the full-resolution artwork separate
// from the individual 1x/2x macOS representations.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let master = root.appendingPathComponent("Artwork/Lenslate.png")
let folder = root.appendingPathComponent(".build/AppIcon.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
guard let source = CGImageSourceCreateWithURL(master as CFURL,nil),
      let artwork = CGImageSourceCreateImageAtIndex(source,0,nil) else {
    fatalError("无法载入 Artwork/Lenslate.png")
}
// The supplied master already includes the macOS margins and card shadow.
precondition(artwork.width == 1024 && artwork.height == 1024, "请使用 1024 × 1024 的透明母版")
for edge in [16,32,128,256,512] {
    for mult in [1,2] {
        let n = edge*mult
        let name = "icon_\(edge)x\(edge)\(mult == 1 ? "" : "@2x").png"
        let output = folder.appendingPathComponent(name)
        if n == artwork.width {
            try Data(contentsOf:master).write(to:output,options:.atomic)
            continue
        }
        let ctx = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(artwork,in:CGRect(x:0,y:0,width:n,height:n))
        let image = NSBitmapImageRep(cgImage:ctx.makeImage()!)
        try image.representation(using:.png,properties:[:])!.write(to:output,options:.atomic)
    }
}
