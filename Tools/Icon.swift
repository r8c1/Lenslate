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
// Bounds at 50% alpha, measured from the lower left of the transparent master.
// Fit the tile, including its thin metal edge, to the macOS icon grid.
let tile = CGRect(x:48,y:57,width:1150,height:1133)
let sx = 824/tile.width, sy = 824/tile.height
let artRect = CGRect(x:100-tile.minX*sx, y:100-tile.minY*sy,
                     width:CGFloat(artwork.width)*sx, height:CGFloat(artwork.height)*sy)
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
