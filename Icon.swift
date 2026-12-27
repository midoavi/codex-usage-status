import AppKit
let root=URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
 for scale in [1,2] {
  let n=size*scale
  let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
  NSGraphicsContext.saveGraphicsState()
  let context=NSGraphicsContext(bitmapImageRep:rep)!
  NSGraphicsContext.current=context
  let g=context.cgContext
  g.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
  let tile=NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:190,yRadius:190)
  NSGradient(starting:NSColor(srgbRed:0.08,green:0.13,blue:0.24,alpha:1),ending:NSColor(srgbRed:0.15,green:0.24,blue:0.42,alpha:1))!.draw(in:tile,angle:60)
  for (r,angle,color) in [(285.0,164.0,NSColor(srgbRed:0.29,green:0.95,blue:0.78,alpha:1)),(158.0,245.0,NSColor(srgbRed:0.59,green:0.69,blue:1,alpha:1))] {
   g.setLineWidth(86)
   g.setLineCap(.round)
   g.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
   g.strokeEllipse(in:CGRect(x:512-r,y:512-r,width:r*2,height:r*2))
   g.setStrokeColor(color.cgColor)
   g.addArc(center:CGPoint(x:512,y:512),radius:r,startAngle:.pi/2,endAngle:angle * .pi/180,clockwise:true)
   g.strokePath()
  }
  NSGraphicsContext.restoreGraphicsState()
  let suffix=scale==2 ? "@2x":""
  try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
 }
}
