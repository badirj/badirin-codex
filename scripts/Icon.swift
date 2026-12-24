import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func rgb(_ hex:Int)->NSColor{
    NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat(hex>>8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
}
for n in [16,32,128,256,512] {
    for retina in [false,true] {
        let s = n * (retina ? 2 : 1)
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:s,pixelsHigh:s,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x:CGFloat(s)/1024,y:CGFloat(s)/1024)
        let shape = NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:196,yRadius:196)
        context.saveGState()
        context.setShadow(offset:CGSize(width:0,height:-15),blur:22,color:NSColor.black.withAlphaComponent(0.30).cgColor)
        rgb(0x15362e).setFill()
        shape.fill()
        context.restoreGState()
        NSGradient(starting:rgb(0x284d43),ending:rgb(0x0a201b))!.draw(in:shape,angle:-62)
        rgb(0x386c5c).setStroke(); shape.lineWidth=3; shape.stroke()
        context.translateBy(x:512,y:512)
        context.rotate(by:-0.415)
        for i in 0..<3 {
            let length:CGFloat = i == 1 ? 520 : 330
            let rect = NSRect(x:CGFloat(i-1)*166-56,y:-length/2,width:112,height:length)
            let bar = NSBezierPath(roundedRect:rect,xRadius:56,yRadius:56)
            NSGradient(starting:rgb([0x45c495,0x98f2c5,0xeffff7][i]),ending:rgb([0x34a982,0x60d9aa,0xc4ffe2][i]))!.draw(in:bar,angle:-90)
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(n)x\(n)" + (retina ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
