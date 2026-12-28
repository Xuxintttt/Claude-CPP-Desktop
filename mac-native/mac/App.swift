import AppKit
import WebKit
import Network
import Foundation
import CryptoKit

let fm = FileManager.default
let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MiniCage")
let pack = root.appendingPathComponent("Packages/Claude-19.56994.1-universal.zip")
let desktop = root.appendingPathComponent("Packages/Application-19.56994.1/Claude.app")
let logURL=root.appendingPathComponent("events.log")
let probeURL="https://ipnet.coffee/ip"
let downloadURL="https://claude.com/download"
let allowedMain=["ipnet.coffee","www.ipnet.coffee","ip.coffee","api.ipify.org","api64.ipify.org","claude.com","www.claude.com","support.claude.com","downloads.claude.ai","www.anthropic.com","anthropic.com"]
let teal=NSColor(srgbRed:0.03,green:0.43,blue:0.32,alpha:1)
let red=NSColor(srgbRed:0.72,green:0.23,blue:0.14,alpha:1)
let ink=NSColor(srgbRed:0.16,green:0.16,blue:0.15,alpha:1)
let dim=NSColor(srgbRed:0.40,green:0.40,blue:0.39,alpha:1)
func note(_ line:String){
 let s=ISO8601DateFormatter().string(from:Date())+" "+line+"\n"
 if let h=try? FileHandle(forWritingTo:logURL){do{try h.seekToEnd();try h.write(contentsOf:Data(s.utf8));try h.close()}catch{}}
}
func label(_ text:String,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor) -> NSTextField{
 let v=NSTextField(labelWithString:text);v.font=NSFont.systemFont(ofSize:size,weight:weight);v.textColor=color;v.lineBreakMode = .byTruncatingTail
 v.setContentCompressionResistancePriority(.defaultLow,for:.horizontal);return v
}
func button(_ title:String,_ target:AnyObject,_ sel:Selector,_ icon:String?=nil)->NSButton{
 let b=NSButton(title:title,target:target,action:sel);b.bezelStyle = .rounded
 b.font=NSFont.systemFont(ofSize:13,weight:.medium)
 if let n=icon{b.image=NSImage(systemSymbolName:n,accessibilityDescription:nil);b.imagePosition = .imageLeading}
 b.setContentCompressionResistancePriority(.required,for:.horizontal)
 return b
}
func row(_ views:[NSView],space:CGFloat=10)->NSStackView{
 let a=NSStackView(views:views);a.orientation = .horizontal;a.spacing=space;a.alignment = .centerY
 return a
}
func pad()->NSView{let v=NSView();v.setContentHuggingPriority(.defaultLow,for:.horizontal);return v}
func edge(_ a:NSView,_ b:NSView,_ top:CGFloat=0,_ x:CGFloat=0,_ bottom:CGFloat=0){
 b.addSubview(a);a.translatesAutoresizingMaskIntoConstraints=false
 NSLayoutConstraint.activate([a.topAnchor.constraint(equalTo:b.topAnchor,constant:top),a.leadingAnchor.constraint(equalTo:b.leadingAnchor,constant:x),a.trailingAnchor.constraint(equalTo:b.trailingAnchor,constant:-x),a.bottomAnchor.constraint(equalTo:b.bottomAnchor,constant:-bottom)])
}
func maskIP(_ ip:String)->String{
 let v=ip.split(separator:".");return v.count == 4 ? "\(v[0]).\(v[1]).•••.\(v[3])" : "待验证"
}
final class Workbench:NSObject,NSApplicationDelegate,NSWindowDelegate,WKNavigationDelegate,WKUIDelegate{
 var win:NSWindow!
 let shell=NSView(),content=NSView()
 let badge=label("●  正在验证",13,.semibold,dim)
 let endpoint=label("尚未放行外网",12,.regular,dim)
 let foot=label("仅保护本窗口里的网页",11,.regular,dim)
 let count=label("",11,.medium,dim)
 let loading=NSProgressIndicator()
 let message=label("正在核对雨云主机公钥",21,.semibold,ink)
 let sub=label("两个出口检查都与保存的固定 IP 一致后，才会加载页面。",13,.regular,dim)
 var reload:NSButton!,openApp:NSButton!,relink:NSButton!,tabs:NSSegmentedControl!
 var view:WKWebView?
 var transport:Process?
 var input:Pipe?
 var buffer=Data()
 var port=0, side=0, generation=0, retries=0, checks=0, connections=0, blocked=0
 var token="",exitIP="",lastStatus="",page="",firstURL=probeURL
 var online=false,ending=false,verifiedDownload=false,didVerify=false,paused=false
 var timer:Timer?
 let qa=CommandLine.arguments.contains("--qa")
 var qaPhase=0
 var tray:NSStatusItem?,trayStatus:NSMenuItem?,monitorTimer:Timer?
 var desktopProcess:Process?
 var requesting=false,checkingClient=false,waitForSide=false,emergency=false,quitting=false
 var lastGuard="unchecked",webRegion="等待页面报告时区与语言"
 var askedAt=Date(),pendingFirst=true
 let keepVisible=CommandLine.arguments.contains("--panel")
 let waitForGuard=CommandLine.arguments.contains("--handoff")
 let noAuto=CommandLine.arguments.contains("--panel-only")
 var webRetry=0
 var nativeCount=0,inspecting=false
 var activeView=""

 func applicationDidFinishLaunching(_ n:Notification){
  try? fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
  if (try? logURL.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) ?? 0 > 1024*1024 {try? Data().write(to:logURL,options:.atomic)}
  if !fm.fileExists(atPath:logURL.path){fm.createFile(atPath:logURL.path,contents:nil,attributes:[.posixPermissions:0o600])}
  note("app start")
  addStatusItem()
  let menu=NSMenu(), appMenu=NSMenu()
  let parent=NSMenuItem();parent.submenu=appMenu;menu.addItem(parent)
  appMenu.addItem(withTitle:"关于 Claude C++",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
  appMenu.addItem(.separator())
  appMenu.addItem(withTitle:"退出 Claude C++",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
  let file=NSMenuItem();let opts=NSMenu(title:"工作台");file.submenu=opts;menu.addItem(file)
  for (t,s,k) in [("重新加载",#selector(refresh),"r"),("显示下载的安装包",#selector(showPackage),"d"),("验证连接",#selector(retry),""),("隔离详情",#selector(details),"i"),("打开官方 Claude",#selector(launchDesktop),"o"),("查看仅含状态的日志",#selector(logs),"l"),("保存当前网页截图",#selector(saveSnapshot),"s")] {
   let opt=opts.addItem(withTitle:t,action:s,keyEquivalent:k);opt.target=self
  }
  let edit=NSMenu();edit.title="编辑";let ed=NSMenuItem();ed.submenu=edit;menu.addItem(ed)
  for (t,s,k) in [("拷贝","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {edit.addItem(withTitle:t,action:Selector(s),keyEquivalent:k)}
  NSApp.mainMenu=menu
  let rect=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1220,height:755)
  win=NSWindow(contentRect:NSRect(x:0,y:0,width:min(rect.width-20,1430),height:min(rect.height-44,1000)),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
  win.title="Claude C++   ·   Mac mini";win.delegate=self;win.isReleasedWhenClosed=false;win.minSize=NSSize(width:975,height:535);win.appearance=NSAppearance(named:.aqua)
  win.backgroundColor=NSColor(srgbRed:0.975,green:0.971,blue:0.96,alpha:1)
  win.contentView=shell
  let img=NSImageView();img.image=NSApp.applicationIconImage;img.imageScaling = .scaleProportionallyUpOrDown
  img.widthAnchor.constraint(equalToConstant:32).isActive=true;img.heightAnchor.constraint(equalToConstant:32).isActive=true
  let brand=label("Claude C++",17,.bold,ink);brand.setContentCompressionResistancePriority(.required,for:.horizontal)
  let subtitle=NSStackView(views:[badge,endpoint]);subtitle.orientation = .vertical; subtitle.spacing=2;subtitle.alignment = .leading
  subtitle.widthAnchor.constraint(greaterThanOrEqualToConstant:142).isActive=true
  tabs=NSSegmentedControl(labels:["住宅评分","桌面自检","官方下载","出口地址"],trackingMode:.selectOne,target:self,action:#selector(choose))
  tabs.selectedSegment=0;tabs.controlSize = .large
  reload=button("",self,#selector(refresh),"arrow.clockwise");reload.imagePosition = .imageOnly;reload.toolTip="刷新当前网页"
  openApp=button("打开 Claude",self,#selector(launchDesktop),"arrow.up.forward.app")
  openApp.isEnabled=false
  relink=button("暂停",self,#selector(toggle),"pause")
  let info=button("",self,#selector(details),"info.circle");info.imagePosition = .imageOnly;info.toolTip="查看网络状态和使用边界"
  let top=row([img,brand,pad(),tabs,reload,pad(),subtitle,info,relink,openApp],space:10)
  shell.addSubview(top);top.translatesAutoresizingMaskIntoConstraints=false
  let bottom=row([foot,pad(),count],space:8)
  shell.addSubview(bottom);bottom.translatesAutoresizingMaskIntoConstraints=false
  content.wantsLayer=true;content.layer?.backgroundColor=NSColor.white.cgColor;content.layer?.cornerRadius=10;content.layer?.masksToBounds=true
  content.layer?.borderWidth=1;content.layer?.borderColor=NSColor(white:0.86,alpha:1).cgColor
  shell.addSubview(content);content.translatesAutoresizingMaskIntoConstraints=false
  NSLayoutConstraint.activate([top.leadingAnchor.constraint(equalTo:shell.leadingAnchor,constant:18),top.trailingAnchor.constraint(equalTo:shell.trailingAnchor,constant:-18),top.topAnchor.constraint(equalTo:shell.topAnchor),top.heightAnchor.constraint(equalToConstant:57),bottom.leadingAnchor.constraint(equalTo:shell.leadingAnchor,constant:17),bottom.trailingAnchor.constraint(equalTo:shell.trailingAnchor,constant:-17),bottom.bottomAnchor.constraint(equalTo:shell.bottomAnchor),bottom.heightAnchor.constraint(equalToConstant:29),content.leadingAnchor.constraint(equalTo:shell.leadingAnchor,constant:10),content.trailingAnchor.constraint(equalTo:shell.trailingAnchor,constant:-10),content.topAnchor.constraint(equalTo:top.bottomAnchor),content.bottomAnchor.constraint(equalTo:bottom.topAnchor)])
  loading.style = .spinning;loading.controlSize = .regular;loading.isDisplayedWhenStopped=false
  win.center();win.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
  showBlock();start()
  timer=Timer.scheduledTimer(withTimeInterval:4,repeats:true){[weak self]_ in self?.send("stats")}
  NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(woke),name:NSWorkspace.didWakeNotification,object:nil)
  verifyOfficial()
 }
 func windowShouldClose(_ sender:NSWindow)->Bool{win.orderOut(nil);return false}
 func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
 func applicationWillTerminate(_ notification:Notification){ending=true;stop();note("app quit")}
 @objc func logs(){NSWorkspace.shared.open(logURL)}
 func showBlock(_ title:String="正在核对雨云主机公钥",_ detail:String="两个出口检查都与保存的固定 IP 一致后，才会加载页面。",_ spin:Bool=true){
  view?.stopLoading();view?.navigationDelegate=nil;view=nil;page=""
  content.subviews.forEach{$0.removeFromSuperview()}
  message.stringValue=title;sub.stringValue=detail
  let retry=button("重新验证",self,#selector(retry),"arrow.clockwise")
  retry.isHidden=spin
  let a=NSStackView(views:[loading,message,sub,retry]);a.orientation = .vertical;a.alignment = .centerX;a.spacing=16
  content.addSubview(a);a.translatesAutoresizingMaskIntoConstraints=false
  NSLayoutConstraint.activate([a.centerXAnchor.constraint(equalTo:content.centerXAnchor),a.centerYAnchor.constraint(equalTo:content.centerYAnchor)])
  if spin{loading.startAnimation(nil)}else{loading.stopAnimation(nil)}
  reload.isEnabled=false;tabs.isEnabled=false;openApp.isEnabled=false
 }
 func send(_ cmd:String){try? input?.fileHandleForWriting.write(contentsOf:Data((cmd+"\n").utf8))}
 func stop(){
  requesting=false;checkingClient=false;waitForSide=false
  generation+=1
  online=false;send("stop");try? input?.fileHandleForWriting.close();input=nil
  transport?.terminationHandler=nil;transport=nil;token="";port=0;side=0
 }
 func start(){
  if ending||paused{return}
  stop();let id=generation
  let p=Process(),channels=Pipe(),out=Pipe()
  p.executableURL=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MiniLink.app/Contents/MacOS/MiniLink")
  p.standardInput=channels;p.standardOutput=out;p.standardError=FileHandle.nullDevice
  p.environment=["HOME":fm.homeDirectoryForCurrentUser.path,"LANG":"en_US.UTF-8","PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]
  input=channels;transport=p;buffer=Data()
  out.fileHandleForReading.readabilityHandler={ [weak self] f in
   let d=f.availableData
   if d.isEmpty{f.readabilityHandler=nil;return}
   DispatchQueue.main.async { guard let s=self,s.generation==id else{return}
    s.buffer.append(d)
    while let i=s.buffer.firstIndex(of:10){let line=Data(s.buffer[..<i]);s.buffer.removeSubrange(...i)
     if let m=try? JSONSerialization.jsonObject(with:line) as? [String:Any]{s.receive(m)}
    }
   }
  }
  p.terminationHandler={ [weak self] _ in
    DispatchQueue.main.asyncAfter(deadline:.now()+0.35){guard let s=self,!s.ending,s.generation==id else{return}
     if s.lastStatus=="keychain" || s.lastStatus=="integrity" {return}
     s.failure("stopped");if s.retries<4 {s.retries+=1;DispatchQueue.main.asyncAfter(deadline:.now()+4){if s.generation==id{s.start()}}}
    }
  }
  do{try p.run()}catch{failure("exec")}
 }
 @objc func woke(){if !paused{retry()}}
 @objc func retry(){
  paused=false;relink.title="暂停";relink.image=NSImage(systemSymbolName:"pause",accessibilityDescription:nil)
  retries=0;lastStatus="";badge.stringValue="●  正在核验";badge.textColor=dim;showBlock();start()
 }
 @objc func toggle(){
  if paused{retry();return}
  paused=true;endNative();stop();relink.title="恢复";relink.image=NSImage(systemSymbolName:"play",accessibilityDescription:nil)
  badge.stringValue="●  已暂停";badge.textColor=red;endpoint.stringValue="未开放外网"
  showBlock("已暂停网络","隧道已关闭，本窗口不会改走本地网络。",false);note("paused")
 }
 func failure(_ status:String){
  lastStatus=status;online=false
  if ["stopped","keychain","integrity","profile","bind","dns_bind"].contains(status){endNative()}
  waitForSide=false
  let messages=["entry_unreachable":"无法连接雨云入口","handshake_timeout":"SSH 握手超时","host_key_changed":"服务器公钥不匹配","authentication_failed":"服务器拒绝登录","exit_mismatch":"出口地址不匹配","unverified":"未取得两项出口证据","recheck":"正在重新核验","disconnected":"SSH 已断开","keychain":"无法读取 Mac 钥匙串","integrity":"组件完整性检查失败","profile":"配置不完整","stopped":"连接组件已退出","exec":"无法打开连接组件","bind":"本机代理端口已被占用","dns_bind":"本机 DNS 端口已被占用"]
  let t=messages[status] ?? "连接未放行"
  let auto=["entry_unreachable","handshake_timeout","unverified","disconnected","recheck"].contains(status)
  badge.stringValue="●  已阻断";badge.textColor=red;endpoint.stringValue=t
  foot.stringValue="网络已暂停  ·  无直连回退"
  showBlock(t,auto ? "网络已经关闭，恢复并通过验证后自动重新加载。":"网络保持关闭。请先核对本机配置，再点击重新验证。",auto)
 }
 func receive(_ m:[String:Any]){
  guard let kind=m["kind"] as? String,let status=m["status"] as? String else{return}
  checks=m["checks"] as? Int ?? 0;connections=m["connections"] as? Int ?? 0;blocked=m["blocked"] as? Int ?? 0
  nativeCount=m["native"] as? Int ?? 0
  count.stringValue="核验 \(checks) 轮   ·   桌面 \(nativeCount)   ·   加密解析 \(m["doh"] as? Int ?? 0)   ·   拒绝 \(blocked)"
  if kind=="stats"{return}
  note("\(kind) \(status) checks=\(checks) sent=\(connections) refused=\(blocked) matches=\(m["matches"] as? Int ?? 0) ms=\(m["ms"] as? Int ?? 0) native=\(nativeCount) doh=\(m["doh"] as? Int ?? 0) localDNS=\(m["supplementalDNS"] as? Int ?? 0) failures=\(m["networkErrors"] as? Int ?? 0)")
  if kind=="ready"{port=m["port"] as? Int ?? 0;side=m["appPort"] as? Int ?? 0;token=m["token"] as? String ?? "";return}
  if kind=="download"{
   if status=="complete"{verifyOfficial();showPackage()}
   else if status=="receiving",let n=m["bytes"] as? Int,let length=m["size"] as? Int,length>0{foot.stringValue="正在下载官方安装包   \(n*100/length)%"}
   else{foot.stringValue="下载未完成（\(status)）。已保留现有文件，不会切换网络。"}
   return
  }
  if kind=="desktop"{if status=="enabled" && waitForSide{testDesktop()};return}
  if kind=="fatal"{failure(status);return}
  if status=="connecting"{badge.stringValue="●  正在验证";badge.textColor=dim;endpoint.stringValue="SSH · 等待出口证据";return}
  if status=="online",m["matches"] as? Int == 2,let ip=m["exit"] as? String,!token.isEmpty,port>0{
   let first = !online;online=true;lastStatus=status;exitIP=ip;retries=0
   badge.stringValue="●  固定出口已核验";badge.textColor=teal;endpoint.stringValue="雨云   \(maskIP(ip))"
   if first{establish();if desktopProcess?.isRunning==true{send("enableDesktop")}};refreshBadge()
   return
  }
  failure(status)
 }
 func establish(){
  guard online,let p=NWEndpoint.Port(rawValue:UInt16(port)) else{return}
  let store=WKWebsiteDataStore.nonPersistent()
  var proxy=ProxyConfiguration(httpCONNECTProxy:.hostPort(host:"127.0.0.1",port:p))
  proxy.allowFailover=false;proxy.applyCredential(username:"local",password:token)
  store.proxyConfigurations=[proxy]
  let config=WKWebViewConfiguration();config.websiteDataStore=store
  config.preferences.javaScriptCanOpenWindowsAutomatically=false
  let v=WKWebView(frame:.zero,configuration:config)
  v.navigationDelegate=self;v.uiDelegate=self;v.allowsBackForwardNavigationGestures=false
  content.subviews.forEach{$0.removeFromSuperview()}
  edge(v,content,1,1,1);view=v
  reload.isEnabled=true;tabs.isEnabled=true;openApp.isEnabled=verifiedDownload
  if qa && qaPhase==0 {navigate("https://api.ipify.org/")}else if !qa && pendingFirst && !noAuto && !keepVisible{
   tabs.selectedSegment=3;navigate("https://api64.ipify.org/")
  }else{choose()}
 }
 @objc func choose(){guard online else{return}
  switch tabs.selectedSegment{
  case 1:
   tabs.selectedSegment=page=="claude.com" ? 2 : (page.contains("ipify.org") ? 3 : 0)
   inspectDesktop()
  case 2:navigate(downloadURL)
  case 3:navigate("https://api64.ipify.org/")
  default:navigate(firstURL)
  }
 }
 @objc func refresh(){if online{choose()}else{retry()}}
 func navigate(_ address:String){
  guard let url=URL(string:address),online,let v=view else{return}
  activeView=address;v.pageZoom=(url.host=="ipnet.coffee") ? 0.79 : 0.90
  foot.stringValue="正在打开 \(url.host ?? "")  ·  独立会话"
  v.load(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35))
 }
 func webView(_ w:WKWebView,decidePolicyFor a:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
  guard online,w===view,let u=a.request.url else{decisionHandler(.cancel);return}
  if a.targetFrame?.isMainFrame==false{decisionHandler(["https","about","blob","data"].contains(u.scheme ?? "") ? .allow:.cancel);return}
  if u.host=="ipnet.coffee" && u.path != "/ip" && u.path != "/ip/" {
   foot.stringValue="网页只开放住宅评分。请用「桌面自检」核对官方客户端的实际连接。"
   decisionHandler(.cancel);return
  }
  if (u.host=="claude.ai" && u.path.contains("/desktop/")) || (u.host=="downloads.claude.ai" && ["zip","dmg"].contains(u.pathExtension)){decisionHandler(.cancel);showPackage();return}
  guard u.scheme=="https",allowedMain.contains(u.host?.lowercased() ?? ""),u.user==nil,u.password==nil else{
   foot.stringValue="此窗口只开放检测和官方下载页面。";decisionHandler(.cancel);return
  }
  if a.targetFrame==nil{decisionHandler(.cancel);navigate(u.absoluteString);return}
  decisionHandler(.allow)
 }
 func webView(_ w:WKWebView,didFinish nav:WKNavigation!){
  guard w===view,online,let h=w.url?.host else{return}
  webRetry=0;page=h;foot.stringValue="\(h)    ·    独立网页数据    ·    禁止直连回退"
  note("web finished \(h) path=\(h=="ipnet.coffee" ? (w.url?.path ?? "") : "")")
  w.evaluateJavaScript("Intl.DateTimeFormat().resolvedOptions().timeZone + '  ·  ' + navigator.language"){[weak self] x,_ in if let str=x as? String, str.count<68 {
   self?.webRegion=str;if self?.qa==true{note("web region "+str)}
  }}
  if h=="api.ipify.org"||h=="api64.ipify.org"{
   w.evaluateJavaScript("document.body.innerText.trim()"){[weak self] x,_ in
    guard let s=self,w===s.view else{return}
    if x as? String != s.exitIP {note("web ip mismatch");s.stop();s.failure("exit_mismatch");return}
    note("web ip matches")
    if s.qa && s.qaPhase==0{s.qaPhase=1;s.tabs.selectedSegment=2;s.navigate(downloadURL)}
   }
  }else if qa && h=="claude.com" && qaPhase==1{
   qaPhase=2
   DispatchQueue.main.asyncAfter(deadline:.now()+5){[weak self] in guard let s=self,s.view===w else{return};s.snapshot("official");DispatchQueue.main.asyncAfter(deadline:.now()+0.9){s.tabs.selectedSegment=0;s.navigate(probeURL)}}
  }else if h=="ipnet.coffee"{
   if qa{
    let landing=w.url?.path ?? ""
    let tag=landing=="/claude" ? "claude-check":"ip-check"
    for t in [8,22,42]{
     DispatchQueue.main.asyncAfter(deadline:.now()+Double(t)){[weak self] in
      guard let s=self,s.view===w,w.url?.path==landing,s.page=="ipnet.coffee" else{return}
      s.snapshot(tag+"-\(t)")
     }
    }
   }
  }
 }
 func webView(_ w:WKWebView,didFailProvisionalNavigation nav:WKNavigation!,withError e:Error){webError(w,e)}
 func webView(_ w:WKWebView,didFail nav:WKNavigation!,withError e:Error){webError(w,e)}
 func webError(_ w:WKWebView,_ e:Error){guard w===view,online else{return};let code=(e as NSError).code;if code == -999{return}
  note("web failure \(code)");foot.stringValue="网页未载入（\(code)） · 保持原出口，请刷新重试"
  if webRetry<2,!activeView.isEmpty{
   let previous=activeView;webRetry+=1
   DispatchQueue.main.asyncAfter(deadline:.now()+Double(webRetry*3)){[weak self] in
    guard let s=self,s.view===w,s.activeView==previous,s.online else{return}
    s.navigate(previous)
   }
  }
 }
 func webViewWebContentProcessDidTerminate(_ w:WKWebView){if w===view && online{note("web process restarted");choose()}}
 func webView(_ w:WKWebView,requestMediaCapturePermissionFor origin:WKSecurityOrigin,initiatedByFrame frame:WKFrameInfo,type:WKMediaCaptureType,decisionHandler:@escaping(WKPermissionDecision)->Void){decisionHandler(.deny)}
 @objc func saveSnapshot(){snapshot("page-\(Int(Date().timeIntervalSince1970))")}
 func snapshot(_ title:String){
  guard let w=view,online else{return}
  let target=root.appendingPathComponent("mac-\(title).png")
  w.takeSnapshot(with:nil){im,_ in
   if let dat=im?.tiffRepresentation,let png=NSBitmapImageRep(data:dat)?.representation(using:.png,properties:[:]){
    try? png.write(to:target,options:.atomic);note("saved \(title)")
   }
  }
 }
 func verifyOfficial(){
  DispatchQueue.global(qos:.utility).async {
   let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/codesign")
   p.arguments=["--verify","--strict","--deep","-R=anchor apple generic and identifier \"com.anthropic.claudefordesktop\" and certificate leaf[subject.OU] = \"Q6L2SF6YDW\"",desktop.path]
   p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
   do{try p.run();p.waitUntilExit()}catch{return}
   let ok=p.terminationStatus==0
   DispatchQueue.main.async{self.verifiedDownload=ok;self.didVerify=true;self.openApp.isEnabled=ok && self.online;note(ok ? "signature valid":"signature missing")}
  }
 }
 @objc func showPackage(){
  if fm.fileExists(atPath:pack.path){NSWorkspace.shared.activateFileViewerSelecting([pack])}
  else if online {send("download");foot.stringValue="正在从 Anthropic 官方分发站下载"}
 }
}

// All code below runs as the logged-in user. The separate network helper runs
// only for the lifetime of this app / its verified desktop client.
let officialID="com.anthropic.claudefordesktop"
let filterFile="/private/var/run/local.minicage.guard"
let helperFile="/Applications/Claude C++.app/Contents/Helpers/NetworkGuard"
let mySession=root.appendingPathComponent("Native",isDirectory:true)
func shellQuoted(_ value:String)->String{"'"+value.replacingOccurrences(of:"'",with:"'\\''")+"'"}
func guardedFile(_ name:String)->Bool {
 var st=stat()
 return lstat(name,&st)==0 && (st.st_mode & S_IFMT)==S_IFREG && st.st_uid==0 && (st.st_mode & 0o022)==0
}
func adminStatus()->String{
 guard guardedFile(filterFile),let row=try? String(contentsOfFile:filterFile,encoding:.utf8) else{return "off"}
 let f=row.split(whereSeparator: {$0.isWhitespace}).map(String.init)
 guard f.count==5,Int32(f[0])==getpid(),UInt32(f[2])==getuid(),let stamp=Double(f[4]),abs(Date().timeIntervalSince1970-stamp)<6 else{return "stale"}
 return f[3]
}
func runLocalCheck(_ path:String,_ args:[String])->(Int32,String){
 let p=Process(),out=Pipe()
 p.executableURL=URL(fileURLWithPath:path);p.arguments=args;p.standardOutput=out;p.standardError=FileHandle.nullDevice
 p.standardInput=FileHandle.nullDevice;p.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":fm.homeDirectoryForCurrentUser.path,"LANG":"en_US.UTF-8"]
 do{try p.run();let d=out.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit();return (p.terminationStatus,String(decoding:d,as:UTF8.self))}catch{return (-1,"")}
}
func desktopIntegrity()->Bool{
 let r=runLocalCheck("/usr/bin/codesign",["--verify","--strict","--deep","-R=anchor apple generic and identifier \"com.anthropic.claudefordesktop\" and certificate leaf[subject.OU] = \"Q6L2SF6YDW\"",desktop.path])
 return r.0==0
}
func privateSpace()->Bool{
 for name in ["","Profile","Config","tmp","Work"] {
  let d=name.isEmpty ? mySession : mySession.appendingPathComponent(name)
  do{try fm.createDirectory(at:d,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])}catch{if !fm.fileExists(atPath:d.path){return false}}
  var st=stat()
  if lstat(d.path,&st) != 0 || st.st_uid != getuid() || (st.st_mode&S_IFMT) != S_IFDIR || (st.st_mode&0o077) != 0{return false}
 }
 return true
}
func networkProof()->(Bool,String){
 let p=runLocalCheck("/usr/sbin/scutil",["--proxy"])
 guard p.0==0,p.1.contains("ProxyAutoConfigEnable : 1"),p.1.contains("http://127.0.0.1:38483/claude.pac") else{return(false,"系统代理未生效")}
 let d=runLocalCheck("/usr/sbin/scutil",["--dns"])
 for name in ["claude.ai","anthropic.com","claude.com","hcaptcha.com"]{
  if !d.1.components(separatedBy:"resolver #").contains(where:{$0.contains(" : "+name+"\n") && $0.contains("127.0.0.1") && $0.contains("38484")}){return(false,"域名解析规则尚未就绪")}
 }
 return(true,"ok")
}
func makeGroupJob(_ target:URL)->(Process,Pipe) {
 let p=Process(),input=Pipe()
 p.executableURL=URL(fileURLWithPath:"/usr/bin/newgrp");p.arguments=["localaccounts"]
 p.currentDirectoryURL=target
 p.environment=["HOME":fm.homeDirectoryForCurrentUser.path,"LANG":"en_US.UTF-8","PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]
 p.standardInput=input;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
 return(p,input)
}
func preflight(_ ip:String,_ privatePort:Int)->(Bool,String){
 guard adminStatus()=="ready",privatePort>1024,privatePort<65536 else{return(false,"网络保护未启动")}
 guard desktopIntegrity() else{return(false,"官方应用签名校验失败")}
 guard privateSpace() else{return(false,"隔离目录的权限不正确")}
 let state=networkProof();if !state.0{return state}
 let canary=runLocalCheck("/usr/bin/nc",["-G","1","-z","127.0.0.1",String(privatePort)])
 guard canary.0==0 else{return(false,"本地检测端口未就绪")}
 let (p,input)=makeGroupJob(mySession),o=Pipe()
 p.standardOutput=o
 let script="""
 umask 077
 test "$(/usr/bin/id -g)" = 61 || exit 21
 test "$(/usr/bin/id -u)" = \(getuid()) || exit 22
 /usr/bin/nc -G 1 -z 127.0.0.1 \(privatePort) >/dev/null 2>&1 && exit 23
 /usr/bin/nc -G 1 -z 127.0.0.1 38483 >/dev/null 2>&1 || exit 24
 exec /usr/bin/curl -q --silent --fail --connect-timeout 6 --max-time 13 --noproxy "" --proxy http://127.0.0.1:38483 --proto '=https' https://api.ipify.org/
 """
 do{
  try p.run();try input.fileHandleForWriting.write(contentsOf:Data((script+"\n").utf8));try input.fileHandleForWriting.close()
  let data=o.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
  if p.terminationStatus==23{return(false,"非授权的回环端口仍可访问")}
  guard p.terminationStatus==0 else{return(false,"受保护通道检测未通过（\(p.terminationStatus)）")}
  guard String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)==ip else{return(false,"桌面通道与固定 IPv4 不一致")}
  guard adminStatus()=="ready" else{return(false,"系统网络已变化")}
  return(true,"ok")
 }catch{return(false,"桌面自检未启动")}
}
extension Workbench{
 func addStatusItem(){
  tray=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
  tray?.button?.image=NSImage(systemSymbolName:"shield.lefthalf.filled",accessibilityDescription:"Claude C++")
  let m=NSMenu()
  trayStatus=m.addItem(withTitle:"正在核验",action:nil,keyEquivalent:"")
  m.addItem(.separator())
  for (t,sel) in [("打开 Claude",#selector(launchDesktop)),("环境检测与官方下载",#selector(panel)),("查看隔离详情",#selector(details)),("定位官方安装包",#selector(showPackage)),("重新验证",#selector(retry))]{
   let x=m.addItem(withTitle:t,action:sel,keyEquivalent:"");x.target=self
  }
  m.addItem(.separator())
  m.addItem(withTitle:"退出 Claude C++ 并关闭通道",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
  tray?.menu=m
  monitorTimer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in self?.monitorClient()}
 }
 @objc func panel(){
  win.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
  if online&&view==nil{establish()}
  if online && tabs.selectedSegment==3 && !qa {tabs.selectedSegment=0;choose()}
 }
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
  if let p=desktopProcess,p.isRunning,let app=NSRunningApplication(processIdentifier:p.processIdentifier){_ = app.unhide();app.activate(options:[.activateAllWindows]);return false}
  if online&&verifiedDownload{launchDesktop()}else{panel()};return false
 }
 func refreshBadge(){
  if !online{return}
  let secured=adminStatus()=="ready"
  badge.stringValue=secured ? "●  桌面保护已启用":"●  固定出口已核验"
  badge.textColor=teal;endpoint.stringValue="雨云   \(maskIP(exitIP))"
  if desktopProcess?.isRunning==true{openApp.title="显示 Claude"}
  else if requesting{openApp.title="正在检查"}
  else{openApp.title="打开 Claude"}
  openApp.isEnabled=verifiedDownload && !requesting && online
  trayStatus?.title=secured ? "已保护  ·  \(maskIP(exitIP))" : "已核对  ·  \(maskIP(exitIP))"
  tray?.button?.image=NSImage(systemSymbolName:secured ? "checkmark.shield.fill":"shield",accessibilityDescription:"Claude C++")
 }
 func monitorClient(){
  let current=adminStatus()
  if current != lastGuard{lastGuard=current;note("shield "+current)}
  if pendingFirst && online && verifiedDownload && !noAuto && (!waitForGuard || current=="ready") && (!qa || qaPhase>=2){
   pendingFirst=false;launchDesktop()
  }
  if online{refreshBadge()}
  else{trayStatus?.title=paused ? "已暂停":"尚未放行";tray?.button?.image=NSImage(systemSymbolName:"exclamationmark.shield",accessibilityDescription:"连接已阻断")}
  if let proc=desktopProcess,proc.isRunning {
   if ["off","stale","filter_failed","closing"].contains(current) {
    if !emergency {note("shield unavailable, ending supervised client");emergency=true;send("disableDesktop");endNative();foot.stringValue="系统网络保护已中止，正在关闭受管客户端。";panel()}
   }
   return
  }
  if requesting&&online&&current=="ready" && !checkingClient && !waitForSide && verifiedDownload {
   waitForSide=true;send("enableDesktop")
  }else if requesting && !checkingClient && Date().timeIntervalSince(askedAt)>38{
   cancelRequest("系统保护尚未就绪，请检查网络或再次打开。")
  }
 }
 func cancelRequest(_ why:String){
  requesting=false;checkingClient=false;waitForSide=false;send("disableDesktop");refreshBadge()
  foot.stringValue=why
  note("desktop blocked "+why);panel()
 }
 func endNative(){
  guard let p=desktopProcess,p.isRunning else{return}
  if let a=NSRunningApplication(processIdentifier:p.processIdentifier),a.bundleIdentifier==officialID{_ = a.terminate()}else{p.terminate()}
 }
 @objc func launchDesktop(){
  if let p=desktopProcess,p.isRunning,let r=NSRunningApplication(processIdentifier:p.processIdentifier){_ = r.unhide();r.activate(options:[.activateAllWindows]);return}
  guard !requesting,online,verifiedDownload,side==38483 else{return}
  if !NSRunningApplication.runningApplications(withBundleIdentifier:officialID).isEmpty {
   foot.stringValue="已有其他 Claude 进程。请先从其菜单退出，避免把窗口交给未受保护的旧进程。";panel();return
  }
  requesting=true;askedAt=Date();refreshBadge()
  foot.stringValue="正在验证独立目录、代理、域名解析和防火墙"
  if adminStatus()=="ready"{monitorClient();return}
  guard guardedFile(helperFile),Bundle.main.bundlePath=="/Applications/Claude C++.app" else{cancelRequest("请使用已安装的 /Applications/Claude C++.app。");return}
  if ["checking","starting","network_wait"].contains(adminStatus()){return}
  let pid=getpid()
  let source="do shell script \"/Applications/Claude\\\\ C++.app/Contents/Helpers/NetworkGuard \(pid)\" with prompt \"为本次 Claude 会话启用出站保护。退出后会撤销本次的代理、DNS 和防火墙规则。\" with administrator privileges"
  DispatchQueue.global(qos:.userInitiated).async { [weak self] in
   let r=runLocalCheck("/usr/bin/osascript",["-e",source])
   DispatchQueue.main.async{[weak self] in
    guard let s=self,s.requesting else{return}
    s.askedAt=Date()
    if r.0 != 0 && adminStatus() != "ready"{s.cancelRequest("本次未获得系统授权。Claude 未打开。")}
   }
  }
 }
 func testDesktop(){
  guard online,requesting,!checkingClient,adminStatus()=="ready" else{waitForSide=false;return}
  waitForSide=false;checkingClient=true
  let ip=exitIP,n=port,id=generation
  DispatchQueue.global(qos:.userInitiated).async{ [weak self] in
   let r=preflight(ip,n)
   DispatchQueue.main.async{[weak self] in
    guard let s=self,s.generation==id,s.requesting else{return}
    s.checkingClient=false
    guard s.online,adminStatus()=="ready",r.0 else{s.cancelRequest(r.1);return}
    note("native preflight ok: signature, profile, scoped DNS, PAC, PF control blocked, pinned IPv4")
    s.spawnOfficial()
   }
  }
 }
 func spawnOfficial(){
  guard !ending,online,adminStatus()=="ready",NSRunningApplication.runningApplications(withBundleIdentifier:officialID).isEmpty else{cancelRequest("启动前状态已变化");return}
  let (p,input)=makeGroupJob(mySession.appendingPathComponent("Work"))
  let cmd="""
  umask 077
  test "$(/usr/bin/id -g)" = 61 || exit 21
  test "$(/usr/bin/id -u)" = \(getuid()) || exit 22
  export APPSESSION=\(shellQuoted(mySession.path))
  export TMPDIR="$APPSESSION/tmp/" CLAUDE_CONFIG_DIR="$APPSESSION/Config"
  export LANG=ko_KR.UTF-8 TZ=Asia/Seoul
  export HTTP_PROXY=http://127.0.0.1:38483 HTTPS_PROXY=http://127.0.0.1:38483 http_proxy=http://127.0.0.1:38483 https_proxy=http://127.0.0.1:38483
  export NODE_USE_ENV_PROXY=1
  export NO_PROXY=localhost,127.0.0.1,::1
  exec \(shellQuoted(desktop.appendingPathComponent("Contents/MacOS/Claude").path)) --user-data-dir="$APPSESSION/Profile" </dev/null
  """
  p.terminationHandler={ [weak self] ended in DispatchQueue.main.async{
   guard let s=self,s.desktopProcess===ended else{return}
   s.desktopProcess=nil;s.refreshBadge();s.send("disableDesktop")
   note("native exited \(ended.terminationStatus)")
   if s.quitting{NSApp.reply(toApplicationShouldTerminate:true);return}
   if ended.terminationStatus != 0 && !s.emergency{s.foot.stringValue="官方应用已退出，可重新打开。";s.panel()}
  }}
  do{
   try p.run();desktopProcess=p;emergency=false;requesting=false
   try input.fileHandleForWriting.write(contentsOf:Data((cmd+"\n").utf8));try input.fileHandleForWriting.close()
   note("native launched")
   foot.stringValue="已启动原版 Claude  ·  专用数据目录  ·  仅开放受控代理"
   refreshBadge()
   DispatchQueue.main.asyncAfter(deadline:.now()+2.0){[weak self] in
    guard let s=self,s.desktopProcess===p,p.isRunning else{return}
    if let a=NSRunningApplication(processIdentifier:p.processIdentifier),a.bundleIdentifier==officialID {
     note("native bundle running")
     if CommandLine.arguments.contains("--verify-start"){
      DispatchQueue.main.asyncAfter(deadline:.now()+10){[weak self] in self?.inspectDesktop(showResults:false)}
     }
     if !s.keepVisible{s.win.orderOut(nil)}
     _ = a.unhide();a.activate(options:[.activateAllWindows])
    }
   }
  }catch{if p.isRunning{p.terminate()};cancelRequest("无法启动受保护的官方应用。")}
 }
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
  if let p=desktopProcess,p.isRunning{
   if quitting{return .terminateLater}
   quitting=true;endNative()
   DispatchQueue.main.asyncAfter(deadline:.now()+12){[weak self] in
    if let s=self,s.quitting,s.desktopProcess?.isRunning==true{s.quitting=false;NSApp.reply(toApplicationShouldTerminate:false);s.panel();s.foot.stringValue="请先在 Claude 中确认退出，保护会继续保留。"}
   }
   return .terminateLater
  }
  return .terminateNow
 }
 func inspectDesktop(showResults:Bool=true){
  if inspecting{return}
  guard online,adminStatus()=="ready",let p=desktopProcess,p.isRunning else{
   if !showResults{return}
   let a=NSAlert()
   a.messageText="还没有可检查的桌面会话"
   a.informativeText="请先打开受保护的 Claude。住宅评分只代表检测窗口的出口，无法替代桌面程序自检。"
   a.addButton(withTitle:"知道了");a.runModal();return
  }
  let id=generation,expectedIP=exitIP,controlPort=port,pid=p.processIdentifier
  inspecting=true
  foot.stringValue="正在复查客户端签名、系统代理、DNS、端口隔离和实际出口…"
  DispatchQueue.global(qos:.userInitiated).async { [weak self] in
   let check=preflight(expectedIP,controlPort)
   let ps=runLocalCheck("/bin/ps",["-ax","-o","pid=,uid=,gid=,comm="])
   let processes=ps.1.split(separator:"\n").compactMap{line -> [String]? in
    let v=line.split(maxSplits:3,omittingEmptySubsequences:true,whereSeparator:{$0==" "||$0=="\t"}).map{String($0).trimmingCharacters(in:.whitespaces)}
    return v.count==4 && v[3].hasPrefix(desktop.path+"/Contents/") ? v:nil
   }
   let ids=processes.map{$0[0]}
   let same=ids.contains(String(pid)) && processes.allSatisfy{$0[1]==String(getuid()) && $0[2]=="61"}
   var established=[String]()
   if !ids.isEmpty{
    let list=runLocalCheck("/usr/sbin/lsof",["-nP","-a","-p",ids.joined(separator:","),"-iTCP","-sTCP:ESTABLISHED","-Fn"])
    if list.0==0{established=list.1.split(separator:"\n").filter{$0.hasPrefix("n")}.map(String.init)}
   }
   let total=established.count
   let local=established.filter{$0.hasSuffix("->127.0.0.1:38483")}.count
   DispatchQueue.main.async { [weak self] in
    guard let s=self else{return}
    s.inspecting=false
    guard id==s.generation,s.online,s.desktopProcess?.processIdentifier==pid,adminStatus()=="ready" else{
     s.foot.stringValue="会话已经变化，请重新自检。";return
    }
    let pass=check.0 && same && total>0 && total==local
    let a=NSAlert()
    a.messageText=pass ? "本次桌面自检通过" : "本次桌面自检未能全部确认"
    a.informativeText="""
    官方签名、专用目录、系统代理、DNS 和出口
    \(check.0 ? "已复核。受保护通道读回预期 IPv4，其他本机端口不可达。" : check.1)

    进程与网络连接
    \(processes.count) 个桌面进程，\(same ? "均在受保护的进程组内" : "进程组尚未全部确认")。
    \(total==0 ? "暂未采到已建立的 TCP 连接，使用客户端后可重试。" : "已建立 \(total) 条 TCP 连接，其中 \(local) 条连接本机专用代理。")

    当前出口    \(maskIP(expectedIP))
    本次结果仅覆盖当前连接，不判断账号权限。应用使用当前 Mac 用户的文件权限。
    """
    a.addButton(withTitle:"完成")
    s.foot.stringValue=a.messageText
    note("desktop check verified=\(check.0) pid_scope=\(same) processes=\(processes.count) tcp=\(total) proxy=\(local)")
    if showResults{a.runModal()}
   }
  }
 }
 @objc func details(){
  let a=NSAlert();a.messageText="网络与环境检查"
  let status=adminStatus()=="ready"
  let a1=online ? "与保存的固定 IPv4 一致，完成 \(checks) 轮核验":"未放行"
  let a2=status ? "已加载。目标域名由本机转入 SSH，TCP 和 UDP 有独立规则。":"未开启桌面保护。只有面板内的 HTTPS 请求使用专用代理。"
  let a3=(desktopProcess?.isRunning==true) ? "正在运行，启动检查已通过":"尚未打开"
  a.informativeText="""
  雨云出口    \(a1)
  服务器公钥    \(online ? "已匹配指定 Ed25519 公钥":"等待验证")
  域名解析    SSH 内的加密 DNS，只取公网 IPv4
  桌面防火墙    \(a2)
  官方签名    \(verifiedDownload ? "Anthropic PBC · 已核验":"尚未通过")
  官方应用    \(a3)
  桌面区域设置    进程采用原配置的 Asia/Seoul 和 ko_KR.UTF-8。Mac 系统设置保留。
  检测窗口    \(webRegion)

  会话使用独立的 Profile、Config 和临时目录。应用仍以当前 Mac 用户运行，保留系统钥匙串、系统标识与该用户的文件权限。仅通过本入口打开的桌面进程受保护。
  """
  a.addButton(withTitle:"知道了");a.addButton(withTitle:"打开状态日志")
  if a.runModal() == .alertSecondButtonReturn{logs()}
 }
}

signal(SIGPIPE,SIG_IGN)
let app=NSApplication.shared
let controller=Workbench()
app.setActivationPolicy(.regular);app.delegate=controller
app.run()

