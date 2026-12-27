import SwiftUI
import Foundation
import AppKit
@main struct Checks {
 @MainActor static func main() throws {
  _ = NSApplication.shared
  let root=NSView(frame:.zero),inner=NSView(frame:.zero)
  let button=NSButton(title:"Install and Relaunch",target:nil,action:nil)
  root.addSubview(inner)
  inner.addSubview(button)
  precondition(matchesInstallButton(root,title:button.title))
  precondition(!matchesInstallButton(root,title:"Different"))
  inner.isHidden=true
  precondition(!matchesInstallButton(root,title:button.title))
  inner.isHidden=false
  button.isEnabled=false
  precondition(!matchesInstallButton(root,title:button.title))
  print("PASS install button detection")
  var prompt=UpdatePrompt()
  precondition(!prompt.unseen && prompt.build==nil)
  prompt.present("10100")
  precondition(prompt.unseen && prompt.build=="10100")
  let oldID=prompt.token
  precondition(prompt.shouldRaise(oldID,enabled:true,quitting:false))
  precondition(!prompt.shouldRaise(oldID,enabled:false,quitting:false))
  precondition(!prompt.shouldRaise(oldID,enabled:true,quitting:true))
  prompt.present("10100")
  precondition(!prompt.shouldRaise(oldID,enabled:true,quitting:false))
  prompt.focused()
  precondition(!prompt.shouldRaise(prompt.token,enabled:true,quitting:false))
  precondition(LaunchReceipt.upgraded(previous:10015,current:10100))
  for previous in [0,10100,10101] {precondition(!LaunchReceipt.upgraded(previous:previous,current:10100))}
  precondition(!prompt.unseen && prompt.build=="10100")
  let session=prompt.token
  precondition(!prompt.markReady(oldID,build:"10100"))
  precondition(!prompt.markReady(session,build:"10015"))
  precondition(prompt.markReady(session,build:"10100"))
  precondition(prompt.unseen && prompt.finalStage)
  let finalID=prompt.token
  precondition(!prompt.markReady(finalID,build:"10100"))
  precondition(!prompt.shouldRaise(finalID,enabled:false,quitting:false))
  precondition(prompt.shouldRaise(finalID,enabled:true,quitting:false))
  prompt.finish()
  precondition(!prompt.finalStage && !prompt.markReady(finalID,build:"10100"))
  precondition(!prompt.unseen && prompt.build==nil)
  print("PASS update prompt lifecycle")
  for flags in 0..<32 {
   let policy=RestartPolicy(preview:flags & 1 != 0,automaticChecks:flags & 2 != 0,
                            automaticDownloads:flags & 4 != 0,optedIn:flags & 8 != 0,
                            quitting:flags & 16 != 0)
   precondition(policy.shouldRestart == (flags == 14))
   var retry=RestartAttempt()
   precondition(retry.take(policy)==(flags == 14))
   precondition(retry.take(policy)==(flags == 14))
   precondition(!retry.take(policy))
  }
  print("PASS restart policy (32 combinations)")
  let now=Date(timeIntervalSince1970:1800000000)
  func limit(_ left:Int,_ seconds:Double)->Limit{Limit(left:left,reset:1800000000+seconds)}
  let suite="qa."+UUID().uuidString
  let store=UserDefaults(suiteName:suite)!
  defer {store.removePersistentDomain(forName:suite)}
  for level in [20,10,5] {
   store.set(true,forKey:"alert"+String(level))
   precondition(alertBody(limit(level+1,60),limit(level,60),now,store) != nil)
   precondition(alertBody(limit(level,60),limit(level,60),now,store) == nil)
  }
  store.set(true,forKey:"reset")
  precondition(alertBody(limit(3,-1),limit(99,3600),now,store) != nil)
  precondition(alertBody(limit(3,-1),Limit(left:99,reset:nil),now,store) == nil)
  precondition(shouldRemind(limit(25,2700),now,45,25,0))
  precondition(!shouldRemind(limit(25,2700),now,45,25,1800002700))
  precondition(!shouldRemind(limit(24,2700),now,45,25,0))
  precondition(!shouldRemind(limit(25,2701),now,45,25,0))
  precondition(weeklyBudget(limit(48,345600),now)==12)
  precondition(weeklyBudget(limit(48,1),now)==48)
  precondition(weeklyBudget(limit(48,0),now)==nil)
  precondition(limit(6,8340).timer(now)=="2h19m")
  precondition(limit(6,0).timer(now)=="Due")
  let iso=ISO8601DateFormatter()
  for pair in [("2026-03-08T01:30:00-05:00","2026-03-08T03:30:00-04:00"),("2026-11-01T01:30:00-04:00","2026-11-01T01:30:00-05:00")] {
   let end=iso.date(from:pair.1)!
   precondition(Limit(left:6,reset:end.timeIntervalSince1970).timer(iso.date(from:pair.0)!)=="1h0m")
  }
  func sample(_ left:Int,_ offset:Double,_ gap:Double)->Reading{
   Reading(time:now.addingTimeInterval(offset-gap),limits:["Weekly":limit(left,offset)])
  }
  let rows=resetRows([sample(90,0,500),sample(20,0,360),sample(70,-900,361),sample(10,-1800,1),sample(50,-7776000,1)],[],now)
  precondition(rows.count==3 && utilization(rows)==85 && utilization([])==nil)
  let cycle=now.addingTimeInterval(7200).timeIntervalSince1970
  let series:[Reading]=(0..<4).map{i in
   Reading(time:now.addingTimeInterval(Double(i-3)*300),limits:["Session":Limit(left:13-i,reset:cycle)])
  }
  let estimate=project(series,"Session",now)!
  precondition(estimate.atRisk && estimate.empty.timeIntervalSince(now)==3000)
  precondition(riskDue(estimate,sent:0) && !riskDue(estimate,sent:cycle))
  precondition(project(series,"Weekly",now)==nil && project(series,"Session",now.addingTimeInterval(331))==nil)
  precondition(project(Array(series.dropFirst()),"Session",now)==nil)
  let boundary=Reading(time:now.addingTimeInterval(60),limits:["Session":Limit(left:4,reset:cycle+3600)])
  precondition(project(series+[boundary],"Session",boundary.time)==nil)
  let totals=dailyPoints(series+[boundary],"Session",boundary.time)
  precondition(totals.count==7 && totals.compactMap{$0.used}.reduce(0,+)==3)
  precondition(dailyPoints([],"Weekly",now).allSatisfy{$0.used==nil})
  let late=Reading(time:now.addingTimeInterval(901),limits:["Session":Limit(left:1,reset:cycle)])
  precondition(dailyPoints(series+[late],"Session",late.time).compactMap{$0.used}.reduce(0,+)==3)
  precondition(!riskDue(Projection(empty:now,unused:0,end:now.addingTimeInterval(299)),sent:0))
  precondition(statusRings(series.last!.limits).isTemplate)
  print("PASS forecasts, alert suppression, daily readings, gaps, resets and rings")
  if let folder=ProcessInfo.processInfo.environment["RENDER_DIR"]{try makeScreens(folder)}
  let scenario=ProcessInfo.processInfo.environment["CASE"]!
  do {
   let answer=try LocalUsage.read()
   switch scenario {
   case "both":precondition(answer["Session"]?.left==6 && answer["Weekly"]?.left==48)
   case "weekly","fallback":precondition(answer.count==1 && answer["Weekly"]?.left==97)
   default:fatalError("unexpected success")
   }
  } catch {
   let expected=["timeout":"timed out","closed":"closed","error":"sign-in","empty":"reported","invalid":"reported","expired":"reported"]
   guard let part=expected[scenario],error.localizedDescription.contains(part),!error.localizedDescription.contains("private detail") else{throw error}
  }
  print("PASS",scenario,TimeZone.current.identifier)
 }
}

@MainActor func makeScreens(_ path:String) throws {
 let m=Monitor()
 m.panelHeight=760
 m.resets=[]
 m.now=Date(timeIntervalSince1970:1798387200)
 let now=m.now
 let session=now.addingTimeInterval(8340).timeIntervalSince1970
 let weekly=now.addingTimeInterval(345600).timeIntervalSince1970
 var rows=[Reading]()
 for day in (1...6).reversed(){
  let start=now.addingTimeInterval(Double(-day)*86400)
  let drop=[0,8,5,12,6,4,7][day]
  rows.append(Reading(time:start,limits:["Weekly":Limit(left:90,reset:weekly)]))
  rows.append(Reading(time:start.addingTimeInterval(300),limits:["Weekly":Limit(left:90-drop,reset:weekly)]))
 }
 for i in 0...12 {
  let limits=["Session":Limit(left:62-i*2,reset:session),"Weekly":Limit(left:52-i/3,reset:weekly)]
  rows.append(Reading(time:now.addingTimeInterval(Double(i-12)*300),limits:limits))
 }
 m.data=rows
 for index in [0,2] {
  let view=Panel(m:m,initialRange:index).background(Color.white).environment(\.colorScheme,.light)
  let host=NSHostingView(rootView:view)
  let window=NSWindow(contentRect:NSRect(x:0,y:0,width:380,height:760),styleMask:[.borderless],backing:.buffered,defer:false)
  window.appearance=NSAppearance(named:.aqua)
  window.contentView=host
  host.frame=NSRect(x:0,y:0,width:380,height:760)
  host.layoutSubtreeIfNeeded()
  window.display()
  RunLoop.current.run(until:Date().addingTimeInterval(0.25))
  host.layoutSubtreeIfNeeded()
  guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else{throw UsageFailure("No image buffer")}
  host.cacheDisplay(in:host.bounds,to:bitmap)
  guard let png=bitmap.representation(using:.png,properties:[:]),png.count>4000 else{throw UsageFailure("Check screenshot capture")}
  try png.write(to:URL(fileURLWithPath:path).appendingPathComponent(index==0 ? "panel.png":"daily.png"))
 }
}
