import AppKit

// Finder draws the draggable application and Applications alias on top.
let target = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let frame = CGRect(x:0,y:0,width:660,height:388)
let center = frame.midX

func color(_ hex:Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat((hex >> 16) & 255)/255,green:CGFloat((hex >> 8) & 255)/255,
            blue:CGFloat(hex & 255)/255,alpha:alpha)
}

func text(_ s:String, y:CGFloat, size:CGFloat, weight:NSFont.Weight, ink:NSColor) {
    let line = NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),
                                                       .foregroundColor:ink])
    line.draw(at:CGPoint(x:(center-line.size().width/2).rounded(),y:y))
}

func glow(at p:CGPoint, radius:CGFloat, hue:Int, alpha:CGFloat) {
    NSGradient(starting:color(hue,alpha),ending:color(hue,0))!
        .draw(fromCenter:p,radius:0,toCenter:p,radius:radius,options:[])
}

func draw() {
    NSGradient(starting:color(0xF7FCFC),ending:color(0xEEF5FB))!.draw(in:frame,angle:90)
    glow(at:CGPoint(x:22,y:10),radius:300,hue:0x3CE6C4,alpha:0.28)
    glow(at:CGPoint(x:624,y:386),radius:325,hue:0x3BAFF1,alpha:0.22)
    glow(at:CGPoint(x:325,y:212),radius:252,hue:0xFFFFFF,alpha:0.92)
    for (x,y,r) in [(-60.0,-57.0,211.0),(720.0,438.0,223.0)] {
        let ring = NSBezierPath(ovalIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r))
        ring.lineWidth = 18
        color(0xFFFFFF,0.24).setStroke()
        ring.stroke()
        ring.lineWidth = 1.4
        color(0xFFFFFF,0.9).setStroke()
        ring.stroke()
    }
    text("安装译镜",y:32,size:28,weight:.bold,ink:color(0x0F3341))
    text("将左侧的译镜图标拖到右侧的「应用程序」文件夹",y:79,size:15,weight:.regular,ink:color(0x3F5D69))

    let arrow = NSBezierPath()
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to:CGPoint(x:301,y:199))
    arrow.line(to:CGPoint(x:366,y:199))
    arrow.move(to:CGPoint(x:349,y:182))
    arrow.line(to:CGPoint(x:366,y:199))
    arrow.line(to:CGPoint(x:349,y:216))
    color(0x008E84).setStroke()
    arrow.stroke()
    for i in 0...1 {
        color(0x008E84,0.27+CGFloat(i)*0.25).setFill()
        NSBezierPath(ovalIn:CGRect(x:276+CGFloat(i)*11,y:196.5,width:5,height:5)).fill()
    }
    color(0x195469,0.14).setFill()
    CGRect(x:83,y:309,width:494,height:1).fill()
    text("安装后，从「应用程序」打开译镜即可开始框选。",y:335,size:13,weight:.medium,ink:color(0x446572))
}

for scale in [1,2] {
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(frame.width)*scale,
                pixelsHigh:Int(frame.height)*scale,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,
                isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let cg = NSGraphicsContext(bitmapImageRep:image)!.cgContext
    cg.translateBy(x:0,y:CGFloat(image.pixelsHigh))
    cg.scaleBy(x:CGFloat(scale),y:-CGFloat(scale))
    NSGraphicsContext.current = NSGraphicsContext(cgContext:cg,flipped:true)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    image.size = frame.size
    let name = scale == 1 ? "install.png" : "install@2x.png"
    try image.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name))
}
