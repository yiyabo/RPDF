import AppKit

let url = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
func color(_ v: Int)->NSColor {
    NSColor(srgbRed:CGFloat(v >> 16)/255,green:CGFloat((v >> 8)&255)/255,blue:CGFloat(v&255)/255,alpha:1)
}
func shadow(_ a:CGFloat,_ b:CGFloat,_ h:CGFloat) {
    let s = NSShadow(); s.shadowBlurRadius = b; s.shadowColor = NSColor.black.withAlphaComponent(a)
    s.shadowOffset = NSSize(width:0,height:h); s.set()
}
func path(_ d:[[CGFloat]]) -> NSBezierPath {
    let p = NSBezierPath()
    for (i,ps) in d.enumerated() {
        if i==0 { p.move(to:.init(x:ps[0],y:ps[1])) }
        else if ps.count == 2 { p.line(to:.init(x:ps[0],y:ps[1])) }
        else { p.curve(to:.init(x:ps[4],y:ps[5]),controlPoint1:.init(x:ps[0],y:ps[1]),controlPoint2:.init(x:ps[2],y:ps[3])) }
    }
    p.close()
    return p
}
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = n*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current = ctx
        let factor = CGFloat(size)/1024
        ctx.cgContext.scaleBy(x:factor,y:factor)
        let base = NSBezierPath(roundedRect:.init(x:97,y:99,width:830,height:830),xRadius:187,yRadius:187)
        shadow(0.24,23,-16)
        color(0x205B50).setFill(); base.fill()
        shadow(0,0,0)
        NSGradient(starting:color(0x489885),ending:color(0x12483F))!.draw(in:base,angle:-75)
        color(0x82BCAB).withAlphaComponent(0.75).setStroke();base.lineWidth = 4;base.stroke()
        shadow(0.25,24,-14)
        let shade = path([[207,297],[207,686],[209,709,228,713,255,706],[512,635],[772,710],[811,715,817,701,817,680],[817,300],[816,276,808,272,782,270],[670,270,596,254,512,215],[434,250,342,268,236,270],[213,272,207,276,207,297]])
        color(0xBCDBD1).setFill();shade.fill()
        shadow(0.16,10,-6)
        let left = path([[242,335],[242,726],[242,749,253,758,276,754],[370,746,453,710,513,646],[513,251],[432,302,360,307,262,312],[249,312,242,319,242,335]])
        let right = path([[512,251],[512,646],[579,718,680,754,759,758],[776,758,783,752,783,730],[783,334],[783,315,776,311,759,310],[650,307,590,296,512,251]])
        color(0xF7F2E0).setFill();left.fill();right.fill()
        shadow(0,0,0)
        NSGradient(starting:color(0xFFFDF4),ending:color(0xE0DCCB))!.draw(in:left,angle:-18)
        NSGradient(starting:color(0xEDE7DA),ending:color(0xFFFFF9))!.draw(in:right,angle:12)
        shadow(0.12,5,-2)
        color(0xE88B4D).setFill()
        path([[608,715],[640,731,661,738,696,745],[696,492],[653,516],[608,464]]).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:url.appendingPathComponent(name))
    }
}
