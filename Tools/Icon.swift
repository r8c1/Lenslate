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
precondition(artwork.width == 1254 && artwork.height == 1254, "请核对母版的透明边距")
// Align the optical bounds of this master to a centered 824 pt tile on
// the 1024 pt macOS icon canvas. Preserve the transparent rounded edges.
let sx = 824.0/1052.0, sy = 824.0/1059.0
let artRect = CGRect(x:100-98*sx, y:100-89*sy, width:1254*sx, height:1254*sy)
for edge in [16,32,128,256,512] {
    for mult in [1,2] {
        let n = edge*mult
        let ctx = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        ctx.interpolationQuality = .high
        ctx.setShadow(offset:CGSize(width:0,height:-10),blur:18,color:CGColor(gray:0,alpha:0.18))
        ctx.draw(artwork,in:artRect)
        let image = NSBitmapImageRep(cgImage:ctx.makeImage()!)
        let name = "icon_\(edge)x\(edge)\(mult == 1 ? "" : "@2x").png"
        try image.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name),options:.atomic)
    }
}
