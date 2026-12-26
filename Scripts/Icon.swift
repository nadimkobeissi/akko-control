import AppKit

// Draw a compact 3-row keyboard at the native scale of each macOS icon.
let output = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
func color(_ hex: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(hex >> 16 & 255)/255, green:CGFloat(hex >> 8 & 255)/255, blue:CGFloat(hex & 255)/255, alpha:alpha)
}
func rect(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat,_ top: Int,_ bottom: Int) {
    let path = NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
    NSGradient(starting:color(bottom),ending:color(top))!.draw(in:path,angle:90)
}
func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
                                  samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width:0,height:-16)
    shadow.shadowBlurRadius = CGFloat(pixels)*0.024
    shadow.shadowColor = color(0x1B0A45,alpha:0.36)
    shadow.set()
    rect(100,100,824,824,190,0xB499FF,0x4B29B3)
    NSGraphicsContext.restoreGraphicsState()
    rect(108,111,808,805,182,0xA790FF,0x5230C9)
    rect(165,250,694,472,82,0x38257D,0x221952)
    rect(165,279,694,452,82,0x524288,0x2F2364)
    rect(190,307,644,398,58,0x211948,0x302264)
    func key(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ highlight:Bool = false) {
        rect(x,y,w,106,20,0xB0A6E5,highlight ? 0x318E9D : 0x9C92D4)
        rect(x,y+15,w,93,20,highlight ? 0x8BFFF1 : 0xFFFFFF,highlight ? 0x48DDC5 : 0xE2DDFF)
    }
    for i in 0..<4 { key(216+CGFloat(i)*122,578,104,i==0) }
    for i in 0..<5 { key(216+CGFloat(i)*122,454,104) }
    key(216,330,104)
    key(338,330,348)
    key(704,330,104)
    func dial(_ x: CGFloat,_ y: CGFloat,_ d: CGFloat,_ c:Int) {
        color(c).setFill()
        NSBezierPath(ovalIn:NSRect(x:x,y:y,width:d,height:d)).fill()
    }
    dial(700,574,112,0x131232)
    dial(700,586,112,0xEDE6FF)
    dial(709,595,94,0x7461DC)
    rect(749,652,14,31,7,0xFFFFFF,0xFFFFFF)
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
for n in [16,32,128,256,512] {
    for k in 1...2 {
        let suffix = k == 1 ? "" : "@2x"
        try draw(n*k).write(to:output.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
    }
}
