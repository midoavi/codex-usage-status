import SwiftUI
import Darwin
import CoreFoundation
import Charts
import UserNotifications
import ServiceManagement
import Sparkle

struct Limit: Codable {
 let left:Int
 let reset:Double?
 var date:Date? { reset.map { Date(timeIntervalSince1970:$0) } }
 func timer(_ now:Date)->String {
  guard let date else{return "—"}
  let m=Int(ceil(date.timeIntervalSince(now)/60))
  if m<=0{return "Due"}
  if m>=1440{return "\(m/1440)d \(m%1440/60)h"}
  return m<60 ? "\(m)m" : "\(m/60)h\(m%60)m"
 }
 var exact:String { date?.formatted(.dateTime.weekday().hour().minute()) ?? "Time unavailable" }
}
func alertBody(_ old:Limit,_ w:Limit,_ now:Date,_ store:UserDefaults)->String? {
 if let d=old.date,d<=now,let next=w.date,next>now,w.left>old.left {
  return store.bool(forKey:"reset") ? "Allowance renewed · \(w.left)% left" : nil
 }
 guard old.reset==w.reset,(w.date ?? .distantFuture)>now else{return nil}
 let crossed=[20,10,5].filter{old.left > $0 && w.left <= $0 && store.bool(forKey:"alert\($0)")}
 guard !crossed.isEmpty else{return nil}
 let levels=crossed.map{"\($0)%"}.joined(separator:", ")
 return "\(w.left)% left · \(levels) " + (crossed.count==1 ? "threshold reached" : "thresholds reached")
}
enum WarningLevel:Int {
 case normal, yellow, orange, red
 init(_ left:Int){
  self = left <= 5 ? .red : left <= 10 ? .orange : left <= 20 ? .yellow : .normal
 }
}
extension WarningLevel {
 // Resolve at draw time using the status item's appearance, independent of the panel.
 func rgb(dark:Bool)->Int? {
  switch self {
  case .normal:return nil
  case .yellow:return dark ? 0xFFE45C : 0x654600
  case .orange:return dark ? 0xFFAE58 : 0x862F00
  case .red:return dark ? 0xFF8585 : 0x9C001A
  }
 }
 var color:NSColor? {
  guard self != .normal else{return nil}
  return NSColor(name:nil){ appearance in
   let dark=appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
   guard let value=self.rgb(dark:dark) else{return .labelColor}
   return NSColor(srgbRed:CGFloat(value >> 16)/255,
                  green:CGFloat((value >> 8) & 255)/255,
                  blue:CGFloat(value & 255)/255,alpha:1)
  }
 }
}
struct Reading:Codable {
 let time:Date
 let limits:[String:Limit]
}
let isPreview=Bundle.main.bundleIdentifier?.hasSuffix(".preview") == true
let prefs=UserDefaults.standard
let names=["Session","Weekly"]
let history=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier?.hasSuffix(".preview") == true ? "CodexUsagePreview/readings.json" : "CodexUsageStatus/readings.json")
struct Projection {
 let empty:Date
 let unused:Double
 let end:Date
 var atRisk:Bool {empty<end}
 func message(_ now:Date)->String {
  if !atRisk{return "At this pace, about \(Int(unused.rounded()))% left at reset"}
  let minutes=max(1,Int(ceil(empty.timeIntervalSince(now)/60)))
  let duration=minutes<60 ? "\(minutes)m":"\(minutes/60)h \(minutes%60)m"
  return "May run out in "+duration+" · "+empty.formatted(.dateTime.weekday().hour().minute())
 }
}
func project(_ readings:[Reading],_ key:String,_ now:Date)->Projection? {
 guard let last=readings.last,last.time<=now,now.timeIntervalSince(last.time)<=330,
       let w=last.limits[key],w.left>0,let end=w.date,end>now else{return nil}
 let span:Double=key=="Session" ? 3600:86400
 var first=last,count=1,level=w.left
 for row in readings.dropLast().reversed(){
  let gap=first.time.timeIntervalSince(row.time)
  guard gap>0,gap<=900,last.time.timeIntervalSince(row.time)<=span,
        let old=row.limits[key],old.reset==w.reset,old.left>=level else{break}
  first=row;level=old.left;count+=1
 }
 let elapsed=last.time.timeIntervalSince(first.time)
 guard count>=4,elapsed>=900,level-w.left>=2 else{return nil}
 let rate=Double(level-w.left)/elapsed
 let empty=last.time.addingTimeInterval(Double(w.left)/rate)
 guard empty>now else{return nil}
 return Projection(empty:empty,unused:max(0,Double(w.left)-rate*end.timeIntervalSince(last.time)),end:end)
}
func riskDue(_ estimate:Projection?,sent:Double)->Bool {
 guard let p=estimate else{return false}
 return p.end.timeIntervalSince1970 != sent && p.end.timeIntervalSince(p.empty)>=300
}
struct DailyPoints:Identifiable {
 let id:Date
 var used:Int?
}
func dailyPoints(_ data:[Reading],_ key:String,_ now:Date,_ calendar:Calendar = .autoupdatingCurrent)->[DailyPoints] {
 let today=calendar.startOfDay(for:now)
 var days=(-6...0).compactMap{calendar.date(byAdding:.day,value:$0,to:today).map{DailyPoints(id:$0)}}
 guard let start=days.first?.id else{return []}
 for (a,b) in zip(data,data.dropFirst()) {
  guard a.time>=start,b.time<=now,b.time>a.time,b.time.timeIntervalSince(a.time)<=900,
        let x=a.limits[key],let y=b.limits[key],let end=y.date,end>b.time,x.reset==y.reset,x.left>=y.left else{continue}
  let day=calendar.startOfDay(for:b.time)
  guard let index=calendar.dateComponents([.day],from:start,to:day).day,days.indices.contains(index) else{continue}
  let total=(days[index].used ?? 0)+(x.left-y.left)
  days[index].used=total
 }
 return days
}
@MainActor func statusRings(_ limits:[String:Limit])->NSImage {
 let image=NSImage(size:NSSize(width:18,height:18))
 image.lockFocus()
 defer{image.unlockFocus()}
 for (i,w) in names.compactMap({limits[$0]}).enumerated(){
  let radius:CGFloat=i==0 ? 7.5:4.2
  let center=NSPoint(x:9,y:9)
  for track in [true,false] {
   if !track && w.left==0{continue}
   let path=NSBezierPath()
   path.lineWidth=2.2
   path.appendArc(withCenter:center,radius:radius,startAngle:90,endAngle:90-(track ? 360:CGFloat(w.left)*3.6),clockwise:true)
   NSColor.black.withAlphaComponent(track ? 0.24:1).setStroke()
   path.stroke()
  }
 }
 image.isTemplate=true
 return image
}

struct RestartPolicy {
 let preview:Bool
 let automaticChecks:Bool
 let automaticDownloads:Bool
 let optedIn:Bool
 let quitting:Bool
 var shouldRestart:Bool { !preview && automaticChecks && automaticDownloads && optedIn && !quitting }
}

struct RestartAttempt {
 var calls=0
 mutating func take(_ policy:RestartPolicy)->Bool {
  guard policy.shouldRestart,calls<2 else{return false}
  calls+=1
  return true
 }
}

@MainActor func matchesInstallButton(_ view:NSView,title:String)->Bool {
 guard !view.isHidden else{return false}
 if let button=view as? NSButton,button.isEnabled,button.title==title{return true}
 return view.subviews.contains { matchesInstallButton($0,title:title) }
}
struct LaunchReceipt {
 static func upgraded(previous:Int,current:Int)->Bool {previous>0 && current>previous}
}
struct UpdatePrompt {
 var finalStage=false
 mutating func markReady(_ id:UUID,build target:String)->Bool {
  guard build==target,token==id,!finalStage else{return false}
  finalStage=true
  token=UUID()
  unseen=true
  return true
 }
 var token=UUID()
 func shouldRaise(_ id:UUID,enabled:Bool,quitting:Bool)->Bool {
  enabled && !quitting && unseen && build != nil && token==id
 }
 var build:String?
 var unseen=false
 mutating func present(_ version:String){token=UUID();finalStage=false;build=version;unseen=true}
 mutating func focused(){unseen=false}
 mutating func finish(){finalStage=false;build=nil;unseen=false}
}

@MainActor final class Monitor:NSObject,ObservableObject,NSApplicationDelegate,SPUUpdaterDelegate,SPUStandardUserDriverDelegate {
 @Published var prompt=UpdatePrompt()
 @Published var updatedVersion:String?
 @Published var foregroundPrompts=prefs.object(forKey:"foreground111") as? Bool ?? true {
  didSet{prefs.set(foregroundPrompts,forKey:"foreground111")}
 }
 private func recordLaunch(_ build:String){
  guard !isPreview,let current=Int(build) else{return}
  let previous=prefs.integer(forKey:"lastRunningBuild111")
  prefs.set(current,forKey:"lastRunningBuild111")
  guard LaunchReceipt.upgraded(previous:previous,current:current) else{return}
  updatedVersion=Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
  DispatchQueue.main.asyncAfter(deadline:.now()+15){[weak self] in
   self?.updatedVersion=nil
   self?.draw()
  }
 }
 var supportsGentleScheduledUpdateReminders:Bool {true}
 func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate:Bool,forUpdate update:SUAppcastItem,state:SPUUserUpdateState){
  guard handleShowingUpdate else{return}
  prompt.present(update.versionString)
  draw()
  guard !state.userInitiated,!isPreview,foregroundPrompts else{return}
  let id=prompt.token
  DispatchQueue.main.asyncAfter(deadline:.now()+0.5){[weak self] in
   guard let self=self,self.prompt.shouldRaise(id,enabled:self.foregroundPrompts,quitting:self.quitting),
         let controller=self.updates,controller.updater.sessionInProgress else{return}
   self.panel.performClose(nil)
   NSApp.activate(ignoringOtherApps:true)
   if controller.updater.canCheckForUpdates {controller.checkForUpdates(nil)}
   NSApp.arrangeInFront(nil)
  }
 }
 func standardUserDriverDidReceiveUserAttention(forUpdate update:SUAppcastItem){
  if !prompt.finalStage {prompt.focused()}
  draw()
 }
 func standardUserDriverWillFinishUpdateSession(){
  stopWatching()
  prompt.finish()
  draw()
 }
 private weak var installWindow:NSWindow?
 private var watchID:UUID?
 private func stopWatching(){
  watchID=nil
  installWindow=nil
 }
 private func readyWindow()->NSWindow? {
  let title=Bundle(for:SPUUpdater.self).localizedString(forKey:"Install and Relaunch",value:"Install and Relaunch",table:"Sparkle")
  return NSApp.windows.first { window in
   guard window.isVisible || window.isMiniaturized,let view=window.contentView else{return false}
   return matchesInstallButton(view,title:title)
  }
 }
 private func raiseInstallWindow(_ window:NSWindow){
  panel.performClose(nil)
  if window.isMiniaturized{window.deminiaturize(nil)}
  NSApp.activate(ignoringOtherApps:true)
  window.makeKeyAndOrderFront(nil)
  window.orderFrontRegardless()
  DispatchQueue.main.asyncAfter(deadline:.now()+0.6){[weak self,weak window] in
   guard let self=self,let window=window,self.installWindow===window,self.prompt.finalStage else{return}
   let focused=NSApp.isActive && window.isKeyWindow
   if focused{self.prompt.focused();self.draw()}
  }
 }
 private func watchForInstall(_ build:String){
  guard !isPreview,!quitting,prompt.build==build,!prompt.finalStage else{return}
  let id=UUID(),session=prompt.token
  watchID=id
  @MainActor func inspect(_ remaining:Int){
   guard watchID==id,!quitting,prompt.token==session else{return}
   if let window=readyWindow(){
    watchID=nil
    guard prompt.markReady(session,build:build) else{return}
    installWindow=window
    if NSApp.isActive && window.isKeyWindow {prompt.focused()}
    else if foregroundPrompts {raiseInstallWindow(window)}
    draw()
   }else if remaining>0 {
    DispatchQueue.main.asyncAfter(deadline:.now()+0.25){inspect(remaining-1)}
   }else{
    watchID=nil
   }
  }
  DispatchQueue.main.async {inspect(120)}
 }
 func showUpdate(){
  guard !isPreview,prompt.build != nil,!quitting else{return}
  if let window=readyWindow(){installWindow=window;raiseInstallWindow(window);return}
  panel.performClose(nil)
  NSApp.activate(ignoringOtherApps:true)
  updates.checkForUpdates(nil)
 }
 private var quitting=false
 private var restartToken:UUID?
 private var attempt=RestartAttempt()
 func interactiveCheck(){
  guard !isPreview,updates.updater.canCheckForUpdates else{return}
  restartToken=nil
  panel.performClose(nil)
  NSApp.activate(ignoringOtherApps:true)
  updates.checkForUpdates(nil)
 }
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
  quitting=true
  restartToken=nil
  return .terminateNow
 }
 func updater(_ updater:SPUUpdater,didExtractUpdate item:SUAppcastItem){watchForInstall(item.versionString)}
 func updater(_ updater:SPUUpdater,willInstallUpdate item:SUAppcastItem){stopWatching()}
 func updaterWillRelaunchApplication(_ updater:SPUUpdater){
  restartToken=nil
 }
 func updater(_ updater:SPUUpdater,didAbortWithError error:Error){
  restartToken=nil
  stopWatching()
 }
 func updater(_ updater:SPUUpdater,didFinishUpdateCycleFor updateCheck:SPUUpdateCheck,error:Error?){
  restartToken=nil
  stopWatching()
 }
 private func policy(_ u:SPUUpdater)->RestartPolicy {
  RestartPolicy(preview:isPreview,automaticChecks:u.automaticallyChecksForUpdates,
                automaticDownloads:u.automaticallyDownloadsUpdates,
                optedIn:prefs.bool(forKey:"restartWhenReady107"),quitting:quitting)
 }
 func updater(_ updater:SPUUpdater, willInstallUpdateOnQuit item:SUAppcastItem,
              immediateInstallationBlock install:@escaping () -> Void)->Bool {
  let p=policy(updater)
  guard prompt.build==nil else{return false}
  guard p.shouldRestart else{return false}
  let token=UUID()
  restartToken=token
  attempt=RestartAttempt()
  // Invoke only after Sparkle receives true. Invalidate delayed work on abort or quit.
  @MainActor func request(){
   guard restartToken==token,prompt.build==nil else{return}
   let current=policy(updater)
   guard attempt.take(current) else{restartToken=nil;return}
   install()
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+1){request()}
  DispatchQueue.main.asyncAfter(deadline:.now()+20){request()}
  DispatchQueue.main.asyncAfter(deadline:.now()+45){[weak self] in
   guard let self=self,self.restartToken==token else{return}
   self.restartToken=nil
  }
  return true
 }
 @Published var resets:[ResetRecord]=(try? JSONDecoder().decode([ResetRecord].self,from:prefs.data(forKey:"resetHistory106") ?? Data())) ?? []
 @Published var data:[Reading]=[]
 @Published var now=Date()
 @Published var busy=false
 @Published var error=""
 @Published var note=""
 @Published var mode=prefs.integer(forKey:"display") {didSet{prefs.set(mode,forKey:"display");draw()}}
 @Published var interval=prefs.integer(forKey:"refreshIntervalSeconds") {didSet{prefs.set(interval,forKey:"refreshIntervalSeconds");next=Date().addingTimeInterval(Double(interval))}}
 @Published var login=SMAppService.mainApp.status == .enabled
 var next=Date.distantPast
 var item:NSStatusItem!
 let panel=NSPopover()
 @Published var panelHeight:CGFloat=490
 var updates:SPUStandardUpdaterController!
 var isCurrent:Bool {
  guard let last=latest,error.isEmpty else{return false}
  return (0...Double(interval+30)).contains(now.timeIntervalSince(last.time))
 }
 var latest:Reading? {data.last}
 func applicationDidFinishLaunching(_ notification:Notification){
  prefs.register(defaults:["lead106":45,"minimum106":25])
  if !(0...4).contains(mode){mode=0}
  if ![60,120,300].contains(interval){interval=120}
  let build=Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
  recordLaunch(build)
  updates=SPUStandardUpdaterController(startingUpdater:!isPreview,updaterDelegate:self,userDriverDelegate:self)
  item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
  item.button?.target=self
  item.button?.action=#selector(toggle)
  item.button?.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
  panel.behavior = .transient
  panel.animates=false
  let host=NSHostingController(rootView:Panel(m:self))
  host.sizingOptions=[]
  host.view.frame=NSRect(x:0,y:0,width:380,height:panelHeight)
  panel.contentViewController=host
  panel.contentSize=host.view.frame.size
  item.button?.sendAction(on:[.leftMouseDown,.rightMouseDown])
  if let bytes=try? Data(contentsOf:history),let saved=try? JSONDecoder().decode([Reading].self,from:bytes){data=saved.filter{$0.time<=now && $0.limits.values.allSatisfy{(0...100).contains($0.left)}}.sorted{$0.time<$1.time}}
  recordResets(data)
  NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake(_:)),name:NSWorkspace.didWakeNotification,object:nil)
  Timer.scheduledTimer(withTimeInterval:10,repeats:true){[weak self] _ in Task{@MainActor in self?.tick()}}
  tick()
 }
 @objc func wake(_ n:Notification){next = .distantPast;tick()}
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
  showDashboard()
  return true
 }
 @objc func toggle(){
  if panel.isShown {panel.performClose(nil);return}
  showDashboard()
 }
 func showDashboard(){
  guard !panel.isShown,let button=item?.button else{return}
  tick()
  let screen=button.window?.screen ?? NSScreen.main
  let height=min(610,max(200,(screen?.visibleFrame.height ?? 600)-48))
  if panelHeight != height {panelHeight=height}
  panel.contentSize=NSSize(width:380,height:height)
  panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
  panel.contentViewController?.view.window?.makeKey()
 }
 func tick(){
  now=Date()
  if let first=data.first,first.time<=now.addingTimeInterval(-604800){
   recordResets(data)
   data.removeAll{$0.time<=now.addingTimeInterval(-604800)}
   save()
  }else if let oldest=resets.last,oldest.end<=now.addingTimeInterval(-90*86400){recordResets([])}
  if now>=next{refresh()}
  draw()
 }
 func draw(){
  guard let b=item?.button else{return}
  let badge=prompt.unseen ? "↑ " : (updatedVersion == nil ? "" : "✓ ")
  let announcement=prompt.unseen ? "Update available. " : (updatedVersion.map{"Updated to "+$0+". "} ?? "")
  guard let limits=latest?.limits,let w=limits["Session"] ?? limits["Weekly"] else{b.image=nil;b.toolTip=nil;b.setAccessibilityLabel(announcement+(busy ? "Reading Codex usage":"Codex usage unavailable"));b.title=badge+(busy ? "Codex …":"Codex !");return}
  let stale = !isCurrent || (w.date ?? .distantFuture)<=now
  let rings=mode>=3
  if rings {b.image=statusRings(limits);b.imagePosition = .imageLeft}
  else {b.image=nil}
  let title=(stale ? "⚠ " : "")+(limits["Session"] == nil ? "7D ":"")+["\(w.left)% · \(w.timer(now))","\(w.left)%",w.timer(now),"",w.timer(now)][mode]
  let level=WarningLevel(w.left)
  let label=NSMutableAttributedString(string:"")
  func append(_ text:String,_ severity:WarningLevel){
   var attrs:[NSAttributedString.Key:Any]=[.font:b.font ?? NSFont.monospacedDigitSystemFont(ofSize:13,weight:.medium)]
   if let color=severity.color{attrs[.foregroundColor]=color}
   label.append(NSAttributedString(string:text,attributes:attrs))
  }
  append(badge+title,level)
  if !rings,limits["Session"] != nil,let weekly=limits["Weekly"],weekly.left<=20 {
   append(" · 7D "+(mode == 2 ? weekly.timer(now) : "\(weekly.left)%"),WarningLevel(weekly.left))
  }
  b.attributedTitle=label
  b.toolTip=names.compactMap{key in limits[key].map{"\(key) · \($0.left)% left · \($0.timer(now)) · \($0.exact)"}}.joined(separator:"\n")
  b.setAccessibilityLabel(announcement+(stale ? "Last reading. ":"") + (b.toolTip ?? "Codex usage"))
 }
 func refresh(){
  if busy{return}
  busy=true
  Task {
   do{
    let result=try await Task.detached(priority:.utility){()->[String:Limit] in
     try LocalUsage.read()
    }.value
    now=Date();error=""
    next=now.addingTimeInterval(Double(interval))
    if let prior=latest {
     let crossed=prior.limits.values.contains { w in
      guard let end=w.date else{return false}
      return end<=now && end>prior.time
     }
     if crossed {recordResets(data)}
    }
    for (key,w) in result {
     headroom(key,w)
     if let d=w.date,d>now{next=min(next,d.addingTimeInterval(1))}
     if let old=latest?.limits[key] {alert(key,old,w)}
    }
    data=data.filter{$0.time>now.addingTimeInterval(-604800)}
    data.append(Reading(time:now,limits:result))
    for key in names{predict(key)}
    save()
   }catch{self.error=error.localizedDescription;next=Date().addingTimeInterval(60)}
   busy=false;draw()
  }
 }
 func save(){
  do{
   try FileManager.default.createDirectory(at:history.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:448])
   try JSONEncoder().encode(data).write(to:history,options:.atomic)
  }catch{note="History could not be saved."}
 }
 func alert(_ key:String,_ old:Limit,_ w:Limit){
  guard let body=alertBody(old,w,now,prefs) else{return}
  let c=UNMutableNotificationContent();c.title="Codex · "+key;c.body=body
  UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:c,trigger:nil),withCompletionHandler:nil)
 }
 func forecast(_ key:String,_ w:Limit)->String {
  guard isCurrent,let end=w.date,end>now else{return "Waiting for a current reading"}
  if w.left==0{return "Allowance used up"}
  return project(data,key,now)?.message(now) ?? "Learning your pace · needs 15 min and 2 points of use"
 }
 func predict(_ key:String){
  guard prefs.bool(forKey:"paceAlert110") else{return}
  let marker="paceSent110"+key
  guard let p=project(data,key,now),riskDue(p,sent:prefs.double(forKey:marker)) else{return}
  let content=UNMutableNotificationContent()
  content.title="Codex · "+key+" may run out before reset"
  content.body=p.message(now)
  let stamp=p.end.timeIntervalSince1970
  prefs.set(stamp,forKey:marker)
  UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:marker+String(stamp),content:content,trigger:nil)){error in
   if error != nil{DispatchQueue.main.async{if prefs.double(forKey:marker)==stamp{prefs.removeObject(forKey:marker)}}}
  }
 }
}
struct Panel:View {
 @ObservedObject var m:Monitor
 init(m:Monitor,initialRange:Int=0){self.m=m;_range=State(initialValue:initialRange)}
 @State var confirmClear=false
 @State var settings=false
 @State var range=0
 @State var dailyKey="Weekly"
 @State var section=0
 @AppStorage("paceAlert110") private var paceAlert=false
 @AppStorage("unusedSession") private var unusedSession=false
 @AppStorage("unusedWeekly") private var unusedWeekly=false
 @AppStorage("lead106") private var lead=45
 @AppStorage("minimum106") private var minimum=25
 @AppStorage("restartWhenReady107") private var restartWhenReady=false
 @State var auto=false
 @State var checks=false
 @AppStorage("alert20") private var alert20=false
 @AppStorage("alert10") private var alert10=false
 @AppStorage("alert5") private var alert5=false
 @AppStorage("reset") private var renewal=false
 @State private var alertsBlocked=false
 var body:some View{
  VStack(spacing:14){
   HStack{
    Image(systemName:"chart.bar.fill").foregroundStyle(.teal)
    Text("Codex Usage").font(.headline)
    Spacer()
    if m.busy{ProgressView().controlSize(.small)}
    Button{m.refresh()}label:{Image(systemName:"arrow.clockwise")}.disabled(m.busy).accessibilityLabel("Refresh usage").help("Refresh now")
    Button{settings.toggle()}label:{Image(systemName:settings ? "xmark":"gearshape")}.accessibilityLabel(settings ? "Close settings":"Open settings").help("Toggle settings")
   }.buttonStyle(.borderless)
   if let version=m.updatedVersion,m.prompt.build==nil {
    Label("Updated to "+version,systemImage:"checkmark.circle.fill").font(.subheadline).foregroundStyle(.green)
   }
   if m.prompt.build != nil {
    HStack{
     Label(m.prompt.finalStage ? "Ready to install":"Update available",systemImage:"arrow.up.circle.fill").font(.subheadline)
     Spacer()
     Button("Show Update"){m.showUpdate()}.accessibilityHint("Bring the Sparkle update window to the front")
    }.padding(9).background(Color.accentColor.opacity(0.10),in:RoundedRectangle(cornerRadius:10))
   }
   ScrollView{
    VStack(alignment:.leading,spacing:12){
     if settings{options}else{
      if !m.error.isEmpty{
       Text(m.latest == nil ? "Couldn’t connect":"Showing the last reading").bold().foregroundStyle(.orange)
       Text(m.error).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
       Button("Try again"){m.refresh()}
      }
      if let reading=m.latest{
       ForEach(names,id:\.self){key in
        if let w=reading.limits[key]{card(key,w)}

       }
       UsagePlan(m:m)
       Picker("History",selection:$range){Text("24 hours").tag(0);Text("7 days").tag(1);Text("Daily use").tag(2)}.pickerStyle(.segmented).labelsHidden()
       if range==2 {dailyGraph}else{graph}
       DisclosureGroup("How to read this"){
        Text("Rings show what’s left. The countdown ends at the local time below it. A warning marks an older reading. The budget spreads your weekly balance evenly over the time left. The five-hour and weekly limits reset independently. Estimates assume your recent pace continues, using up to one hour for the session and one day for the week.").fixedSize(horizontal:false,vertical:true)
       }.font(.caption)
      }else if m.error.isEmpty{
       VStack(alignment:.leading,spacing:12){
        Label(m.busy ? "Reading your limits…" : "No reading yet",systemImage:"clock").font(.headline)
        Text("Install ChatGPT or Codex in Applications and sign in to Codex.").fixedSize(horizontal:false,vertical:true)
        if !m.busy{Button("Refresh now"){m.refresh()}}
       }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Color.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
      }
     }
     if !m.note.isEmpty{Text(m.note).foregroundStyle(.secondary)}
    }.frame(maxWidth:.infinity,alignment:.leading).padding(2)
   }
   Divider()
   HStack{
    Text(m.latest.map{"Updated "+$0.time.formatted(date:.abbreviated,time:.shortened)} ?? (m.busy ? "Connecting…" : "No reading")).font(.caption).foregroundStyle(.secondary)
    Spacer()
    Button("Quit"){NSApp.terminate(nil)}.buttonStyle(.borderless)
   }
  }.padding(16).frame(width:380,height:m.panelHeight)
  .onExitCommand { m.panel.performClose(nil) }
  .onAppear{guard !isPreview, m.updates != nil else{return};checks=m.updates.updater.automaticallyChecksForUpdates;auto=m.updates.updater.automaticallyDownloadsUpdates}
 }
 func card(_ key:String,_ w:Limit)->some View{
  let color:Color=w.left<=5 ? .red:w.left<=20 ? .orange:key=="Session" ? .teal:.indigo
  return VStack(alignment:.leading,spacing:10){
   HStack(spacing:14){
    ZStack{
     Circle().stroke(.secondary.opacity(0.14),lineWidth:6)
     Circle().trim(from:0,to:CGFloat(w.left)/100).stroke(color.gradient,style:StrokeStyle(lineWidth:6,lineCap:.round)).rotationEffect(.degrees(-90))
     Text("\(w.left)%").font(.system(size:16,weight:.bold,design:.rounded))
    }.frame(width:58,height:58).accessibilityLabel("\(w.left) percent left")
    VStack(alignment:.leading,spacing:5){
     Text(key=="Session" ? "5-hour session":"Weekly").bold()
     Text("\(100-w.left)% used").font(.caption).foregroundStyle(.secondary)
    }
    Spacer()
    VStack(alignment:.trailing,spacing:4){
     Text(w.timer(m.now)).font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit()
     Text(w.exact).font(.caption).foregroundStyle(.secondary)
    }.help("Time until reset and local reset time")
   }
   Text(m.forecast(key,w)).font(.caption).foregroundStyle(.secondary)
  }.padding(14).background(color.opacity(0.075),in:RoundedRectangle(cornerRadius:16))
 }
 var dailyGraph:some View {
  let keys=names.filter{key in m.data.contains{$0.limits[key] != nil}}
  let key=keys.contains(dailyKey) ? dailyKey:(keys.first ?? "Weekly")
  let days=dailyPoints(m.data,key,m.now)
  return VStack(alignment:.leading,spacing:8){
   if keys.count>1 {
    Picker("Daily limit",selection:$dailyKey){ForEach(keys,id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented)
   }
   Text(key+" · percentage points used").font(.caption.bold())
   HStack(alignment:.bottom,spacing:6){
    ForEach(days){day in
     VStack(spacing:5){
      Text(day.used.map{String($0)} ?? "–").font(.caption.monospacedDigit())
      let peak=max(1,days.compactMap{$0.used}.max() ?? 1)
      RoundedRectangle(cornerRadius:4).fill(key=="Weekly" ? Color.indigo:Color.teal)
       .frame(height:max(1,CGFloat(day.used ?? 0)*64/CGFloat(peak))).opacity(day.used == nil ? 0:1)
      Text(day.id.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
     }.frame(maxWidth:.infinity).accessibilityElement(children:.ignore)
      .accessibilityLabel(day.id.formatted(date:.abbreviated,time:.omitted))
      .accessibilityValue(day.used.map{String($0)+" points used"} ?? "No readings")
    }
   }
   Text("Observed drops by local day. A dash means no comparable readings. Gaps over 15 minutes and resets are excluded.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
  }
 }
 var graph:some View{
  let start=m.now.addingTimeInterval(range==1 ? -604800:-86400)
  let rows=m.data.filter{$0.time>=start}
  let strideSize=max(1,rows.count/300)
  return VStack(alignment:.leading){
   Text(m.latest?.limits["Session"] == nil ? "Weekly allowance remaining" : "Remaining · Session in teal, weekly in indigo").font(.caption).foregroundStyle(.secondary)
   Chart{
    ForEach(names,id:\.self){key in
     ForEach(Array(stride(from:0,to:rows.count,by:strideSize)),id:\.self){i in
      if let w=rows[i].limits[key]{
       PointMark(x:.value("Time",rows[i].time),y:.value("Remaining",w.left)).symbolSize(8).foregroundStyle(key=="Session" ? Color.teal:Color.indigo).accessibilityLabel(key).accessibilityValue("\(w.left) percent left, \(rows[i].time.formatted())")
      }
     }
    }
   }.chartXScale(domain:start...m.now).chartYScale(domain:0...100).frame(height:100)
  }
 }
 func alertOption(_ title:String,_ enabled:Binding<Bool>)->some View{
  Toggle(title,isOn:enabled).toggleStyle(.checkbox).onChange(of:enabled.wrappedValue){selected in
   guard selected else{return}
   UNUserNotificationCenter.current().requestAuthorization(options:[.alert]){ok,_ in
    DispatchQueue.main.async{alertsBlocked = !ok}
   }
  }
 }
 var updatesLastCheck:Date? {isPreview ? nil : m.updates?.updater.lastUpdateCheckDate}
 @ViewBuilder var options:some View{
  Picker("Settings",selection:$section){
   Text("General").tag(0);Text("Display").tag(1);Text("Notifications").tag(2);Text("Updates").tag(3)
  }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
  if section==0 {
  Picker("Refresh",selection:$m.interval){ForEach([60,120,300],id:\.self){Text("\($0/60) min").tag($0)}}
  Toggle("Open at login",isOn:Binding(get:{m.login},set:{v in
   do{if v{try SMAppService.mainApp.register()}else{try SMAppService.mainApp.unregister()}
    m.login=SMAppService.mainApp.status == .enabled
    if v && !m.login{m.note="Approve in System Settings → Login Items."}
   }catch{m.note=error.localizedDescription}
  }))
  Divider()
  Text("This Mac keeps readings for 7 days and reset summaries for 90 days. Clear history when switching accounts.").font(.caption)
  Button("Clear history"){confirmClear=true}.disabled(m.busy)
   .confirmationDialog("Clear readings and reset history on this Mac?",isPresented:$confirmClear){
    Button("Clear history",role:.destructive){
     m.data=[];m.resets=[];prefs.removeObject(forKey:"resetHistory106")
     for key in names{prefs.removeObject(forKey:"sent106"+key);prefs.removeObject(forKey:"paceSent110"+key)}
     m.save();m.refresh()
    }
   }
  }else if section==1{
   Picker("Menu bar",selection:$m.mode){
    Text("Percentage and countdown").tag(0)
    Text("Percentage").tag(1)
    Text("Countdown").tag(2)
    Text("Rings").tag(3)
    Text("Rings and countdown").tag(4)
   }
   Text("The outer ring shows session balance and the inner ring shows weekly balance. A single ring shows the available limit.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
  }else if section==2{
  Text("Notify me for either limit").bold()
  VStack(alignment:.leading,spacing:12){
   alertOption("Likely to run out before reset",$paceAlert)
   if paceAlert {Text("Once per limit per reset, when recent use suggests you’ll run out at least five minutes early.").font(.caption).fixedSize(horizontal:false,vertical:true)}
   alertOption("20% remaining",$alert20)
   alertOption("10% remaining",$alert10)
   alertOption("5% remaining",$alert5)
   alertOption("Allowance renewed",$renewal)
   Group {
   Divider()
   Text("Unused allowance reminders").bold()
   alertOption("Before a session resets",$unusedSession)
   alertOption("Before the week resets",$unusedWeekly)
   if unusedSession || unusedWeekly {
    Picker("Remind me",selection:$lead){
     ForEach([15,30,45,60,120],id:\.self){Text("\($0) min before reset").tag($0)}
    }
    Picker("If at least",selection:$minimum){
     ForEach([5,10,15,20,25,30,40,50,75],id:\.self){Text("\($0)% remains").tag($0)}
    }
    Text("Once per limit, on the first qualifying refresh.").font(.caption).foregroundStyle(.secondary)
   }
   }
   if alertsBlocked && (paceAlert || alert20 || alert10 || alert5 || renewal || unusedWeekly || unusedSession) {
    Text("Choices saved. Allow notifications in System Settings → Notifications.").font(.caption).fixedSize(horizontal:false,vertical:true)
   }
  }.onAppear{
   UNUserNotificationCenter.current().getNotificationSettings{state in
    let blocked=state.authorizationStatus == .denied
    DispatchQueue.main.async{alertsBlocked=blocked}
   }
  }
  }else{
  Text("Updates · "+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).bold()
  if !isPreview,let last=updatesLastCheck {Text("Last check "+last.formatted()).font(.caption)}
  if isPreview {Text("Updates are disabled in this preview.")} else {
  Button("Check for Updates…"){m.interactiveCheck()}.disabled(m.prompt.build != nil)
  Toggle("Bring update prompts to the front",isOn:$m.foregroundPrompts)
  Toggle("Check automatically",isOn:$checks).onChange(of:checks){v in m.updates.updater.automaticallyChecksForUpdates=v;if !v{auto=false}}
  Toggle("Download and install automatically",isOn:$auto).disabled(!checks).onChange(of:auto){m.updates.updater.automaticallyDownloadsUpdates=$0}
  if checks && auto {
   Toggle("Restart when an update is ready",isOn:$restartWhenReady)
   Text(restartWhenReady ? "The app restarts when possible. Some updates need your approval." : "Background updates can install when you quit. Open the app again from Applications.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
  }
  }
  Divider()
  }

 }
}
#if !QA
@main struct Main{
 @MainActor static func main(){
  let app=NSApplication.shared
  let delegate=Monitor()
  app.delegate=delegate
  app.setActivationPolicy(.accessory)
  withExtendedLifetime(delegate){app.run()}
 }
}


#endif
struct UsageFailure: LocalizedError {
 let message:String
 var errorDescription:String? { message }
 init(_ message:String){ self.message=message }
}
enum LocalUsage {
 static func read() throws -> [String:Limit] {
  let home=FileManager.default.homeDirectoryForCurrentUser.path
  var paths=[ProcessInfo.processInfo.environment["CODEX_BIN"]].compactMap{$0}
  #if !QA
  for folder in ["/Applications",home+"/Applications"] {
   for app in ["ChatGPT","Codex"] {
    for suffix in ["codex-cli/bin/codex","codex-cli/CodexCLI.app/Contents/MacOS/codex","codex"] {
     paths.append(folder+"/"+app+".app/Contents/Resources/"+suffix)
    }
   }
  }
  paths += ["/opt/homebrew/bin/codex","/usr/local/bin/codex"]
  #endif
  guard let path=paths.first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{
   throw UsageFailure("Install ChatGPT or Codex in Applications, sign in, then refresh.")
  }
  do{return try request(path,["app-server","--stdio"])}
  catch is LaunchFailure{return try request(path,["app-server"])}
  catch let e as UsageFailure{throw e}
  catch{return try request(path,["app-server"])}
 }
 struct LaunchFailure:LocalizedError {
  var errorDescription:String?{"Codex closed the connection. Update Codex and check your sign-in."}
 }
 static func request(_ path:String,_ args:[String]) throws -> [String:Limit] {
  let p=Process(),input=Pipe(),output=Pipe()
  p.executableURL=URL(fileURLWithPath:path)
  p.arguments=args
  p.standardInput=input
  p.standardOutput=output
  p.standardError=FileHandle.nullDevice
  _ = fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
  try p.run()
  #if QA
  let limit=2.0
  #else
  let limit=20.0
  #endif
  let deadline=ProcessInfo.processInfo.systemUptime+limit
  defer {
   try? input.fileHandleForWriting.close()
   if p.isRunning{_ = Darwin.kill(p.processIdentifier,SIGKILL)}
   try? output.fileHandleForReading.close()
  }
  func send(_ obj:[String:Any]) throws {
   var bytes=try JSONSerialization.data(withJSONObject:obj)
   bytes.append(10)
   try input.fileHandleForWriting.write(contentsOf:bytes)
  }
  try send(["method":"initialize","id":1,"params":["clientInfo":["name":"codex_usage_status","title":"Codex Usage Status","version":"1.1.0"],"capabilities":["experimentalApi":true]] as [String:Any]])
  var buffer=Data(),expected=1
  let fd=output.fileHandleForReading.fileDescriptor
  var bytes=[UInt8](repeating:0,count:16384)
  while true {
   let remaining=deadline-ProcessInfo.processInfo.systemUptime
   var watch=pollfd(fd:fd,events:Int16(POLLIN),revents:0)
   let ready=remaining>0 ? Darwin.poll(&watch,1,Int32(ceil(remaining*1000))) : 0
   if ready==0{throw UsageFailure("Codex timed out. Check your connection and try again.")}
   if ready<0 && errno==EINTR{continue}
   guard ready>0 else{throw LaunchFailure()}
   let count=bytes.withUnsafeMutableBytes{Darwin.read(fd,$0.baseAddress,$0.count)}
   if count<0 && errno==EINTR{continue}
   guard count>0 else{throw LaunchFailure()}
   buffer.append(contentsOf:bytes.prefix(count))
   if buffer.count>4194304 {throw UsageFailure("Unexpected response size from Codex.")}
   while let end=buffer.firstIndex(of:10) {
    let line=Data(buffer.prefix(upTo:end))
    buffer.removeSubrange(buffer.startIndex...end)
    guard let obj=try? JSONSerialization.jsonObject(with:line) as? [String:Any],obj["id"] as? Int == expected else{continue}
    if obj["error"] != nil {throw UsageFailure("Codex could not read your limits. Check your sign-in and try again.")}
    if expected==1 {
     expected=2
     try send(["method":"initialized"])
     try send(["method":"account/rateLimits/read","id":2,"params":["excludeResetCreditDetails":true]])
     continue
    }
    let result=obj["result"] as? [String:Any]
    let buckets=result?["rateLimitsByLimitId"] as? [String:Any]
    let limits=(buckets?["codex"] as? [String:Any]) ?? (result?["rateLimits"] as? [String:Any])
    var answer=[String:Limit]()
    for (field,fallback) in [("primary","Session"),("secondary","Weekly")] {
     guard let w=limits?[field] as? [String:Any],let used=w["usedPercent"] as? NSNumber,CFGetTypeID(used) != CFBooleanGetTypeID(),(0...100).contains(used.doubleValue) else{continue}
     let key=[300:"Session",10080:"Weekly"][w["windowDurationMins"] as? Int ?? 0] ?? fallback
     let stamp=(w["resetsAt"] as? NSNumber)?.doubleValue
     guard stamp.map({$0>1_000_000_000 && $0<253_402_300_800}) ?? true else{continue}
     if let stamp,stamp<=Date().timeIntervalSince1970{continue}
     answer[key]=Limit(left:100-used.intValue,reset:stamp)
    }
    guard !answer.isEmpty else{throw UsageFailure("Codex hasn’t reported any limits for this account yet.")}
    return answer
   }
  }
 }
}
struct ResetRecord:Codable,Identifiable {
 let key:String
 let end:Date
 let observed:Date
 let left:Int
 var id:String {key+String(end.timeIntervalSince1970)}
 var reliable:Bool {end>observed && end.timeIntervalSince(observed)<=360}
}

func weeklyBudget(_ w:Limit,_ now:Date)->Double? {
 guard let end=w.date,end>now else{return nil}
 return Double(w.left)*min(1,86400/end.timeIntervalSince(now))
}
func utilization(_ rows:[ResetRecord])->Double? {
 let valid=rows.filter{$0.reliable}
 guard !valid.isEmpty else{return nil}
 return Double(valid.reduce(0){$0+100-$1.left})/Double(valid.count)
}
func resetRows(_ samples:[Reading],_ resets:[ResetRecord],_ now:Date)->[ResetRecord]{
  var byID=Dictionary(resets.map{($0.id,$0)},uniquingKeysWith:{a,b in a.observed>b.observed ? a:b})
  let cutoff=now.addingTimeInterval(-90*86400)
  for sample in samples {
   for (key,w) in sample.limits {
    guard let end=w.date,end<=now,end>cutoff,sample.time<end else{continue}
    let r=ResetRecord(key:key,end:end,observed:sample.time,left:w.left)
    if let prior=byID[r.id],prior.observed>=r.observed{continue}
    byID[r.id]=r
   }
  }
  return byID.values.filter{$0.end>cutoff}.sorted{$0.end>$1.end}
}
func shouldRemind(_ w:Limit,_ now:Date,_ lead:Int,_ minimum:Int,_ sent:Double)->Bool {
 guard let end=w.date else{return false}
 let seconds=end.timeIntervalSince(now)
 return seconds>0 && seconds<=Double(lead)*60 && w.left>=minimum && sent != end.timeIntervalSince1970
}
extension Monitor {
 func recordResets(_ samples:[Reading]){
  resets=resetRows(samples,resets,now)
  if let bytes=try? JSONEncoder().encode(resets){prefs.set(bytes,forKey:"resetHistory106")}
 }
 func headroom(_ key:String,_ w:Limit){
  guard prefs.bool(forKey:"unused"+key),let end=w.date else{return}
  let lead=prefs.integer(forKey:"lead106")
  let minimum=prefs.integer(forKey:"minimum106")
  let marker="sent106"+key
  guard shouldRemind(w,now,lead,minimum,prefs.double(forKey:marker)) else{return}
  let content=UNMutableNotificationContent()
  content.title="Codex · "+key+" reset soon"
  content.body="\(w.left)% remaining · resets in \(w.timer(now))"
  let stamp=end.timeIntervalSince1970
  prefs.set(stamp,forKey:marker)
  UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:marker+String(stamp),content:content,trigger:nil)){failure in
   if failure != nil {DispatchQueue.main.async{if prefs.double(forKey:marker)==stamp{prefs.removeObject(forKey:marker)}}}
  }
 }
}

struct UsagePlan:View {
 @ObservedObject var m:Monitor
 @State private var scope="Weekly"
 @State private var expanded=false
 @State private var all=false
 var body:some View{
  VStack(alignment:.leading,spacing:10){
   if let w=m.latest?.limits["Weekly"],let end=w.date,end>m.now,m.isCurrent{
    let remaining=end.timeIntervalSince(m.now)
    let allowance=weeklyBudget(w,m.now) ?? 0
    HStack{
     Label(remaining<=86400 ? "Until reset":"Next 24 hours",systemImage:"calendar").font(.subheadline.weight(.medium))
     Spacer()
     Text(String(format:"%.1f%% of weekly limit",allowance)).font(.subheadline.bold()).monospacedDigit()
    }
    Text("Even pace across the time left this week. Session limits still apply.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
   }
   DisclosureGroup(isExpanded:$expanded){
    VStack(alignment:.leading,spacing:10){
     Picker("Limit",selection:$scope){ForEach(names,id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented).labelsHidden()
     let rows=m.resets.filter{$0.key==scope}
     let valid=rows.filter{$0.reliable}
     if valid.isEmpty{
      Text("Your score appears after a reading within six minutes of a reset.").foregroundStyle(.secondary)
     }else{
      let score=utilization(valid) ?? 0
      HStack(alignment:.firstTextBaseline){
       Text(String(format:"%.0f%%",score)).font(.title.bold()).monospacedDigit()
       Text("average used · \(valid.count) resets").foregroundStyle(.secondary)
      }
      Text(String(format:"%.0f%% unused on average",100-score)).font(.caption)
      ProgressView(value:score,total:100).tint(scope=="Weekly" ? .indigo:.teal)
     }
     ForEach(Array(rows.prefix(all ? rows.count:5))){r in
      HStack{
       Text(r.end.formatted(.dateTime.month().day().hour().minute()))
       Spacer()
       Text(r.reliable ? "≈ \(r.left)% unused":"Reading too early").monospacedDigit()
      }.font(.caption)
     }
     if rows.count>5{Button(all ? "Show fewer":"Show all \(rows.count) resets"){all.toggle()}.buttonStyle(.link)}
     Text("Last 90 days. Each reset counts equally. Older readings are excluded from the average.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }.padding(.top,8)
   }label:{Label("Utilization & reset history",systemImage:"clock.arrow.circlepath").font(.subheadline.weight(.medium))}
  }.padding(12).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:14))
 }
}
