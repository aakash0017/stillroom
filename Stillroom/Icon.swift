import AppKit
let dir = URL(fileURLWithPath: ".build/Stillroom.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let side = n * scale
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
        let c = NSGraphicsContext.current!.cgContext
        c.scaleBy(x:CGFloat(side)/100,y:CGFloat(side)/100)
        c.addPath(CGPath(roundedRect:CGRect(x:7,y:7,width:86,height:86),cornerWidth:20,cornerHeight:20,transform:nil))
        c.clip()
        c.setFillColor(red:0.95,green:0.91,blue:0.8,alpha:1)
        c.fill(CGRect(x:0,y:0,width:100,height:100))
        c.setFillColor(red:0.83,green:0.37,blue:0.2,alpha:1)
        c.fillEllipse(in:CGRect(x:40,y:41,width:36,height:36))
        for (a,b,t) in [(41.0,70.0,0.58),(63,17,0.37),(25,50,0.20)] {
            c.setFillColor(red:t*0.61,green:t,blue:t*0.86,alpha:1)
            c.move(to:.init(x:0,y:0)); c.addLine(to:.init(x:0,y:a))
            c.addCurve(to:.init(x:100,y:b),control1:.init(x:35,y:a+8),control2:.init(x:61,y:b-20))
            c.addLine(to:.init(x:100,y:0)); c.fillPath()
        }
        NSGraphicsContext.current = nil
        try image.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(n)x\(n)" + (scale == 2 ? "@2x":"") + ".png"))
    }
}
