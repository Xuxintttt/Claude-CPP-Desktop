import Foundation
import Security
import CryptoKit
import Darwin

// Immutable, non-UI child. Only the matching sealed transport receives the profile over stdin.
let engineDigest = "__ENGINE_SHA__"
let home = FileManager.default.homeDirectoryForCurrentUser
let support = home.appendingPathComponent("Library/Application Support/MiniCage", isDirectory:true)
let fm = FileManager.default
let state = support.appendingPathComponent("enrol.status")
let item: [String:Any] = [
 kSecClass as String:kSecClassGenericPassword,
 kSecAttrService as String:"local.minicage.verified-ssh.v3",
 kSecAttrAccount as String:"Rainyun · Mac mini",
]
func putStatus(_ text:String) {try? Data(text.utf8).write(to:state,options:.atomic)}
func fail(_ why:String)->Never{
 let msg = "{\"kind\":\"fatal\",\"status\":\""+why+"\"}\n"
 FileHandle.standardOutput.write(Data(msg.utf8))
 exit(2)
}
func getProfile() -> (OSStatus,Data?){
 var q=item
 q[kSecReturnData as String]=true
 q[kSecMatchLimit as String]=kSecMatchLimitOne
 var found:CFTypeRef?
 let s=SecItemCopyMatching(q as CFDictionary,&found)
 return (s,found as? Data)
}
func enroll() {
 let src=support.appendingPathComponent("initial.pipe").path
 var st=stat()
 guard lstat(src,&st)==0,(st.st_mode&S_IFMT)==S_IFIFO,st.st_uid==getuid(),(st.st_mode & 0o077)==0 else{putStatus("invalid pipe");return}
 alarm(45)
 let fd=open(src,O_RDONLY|O_NOFOLLOW)
 guard fd>=0 else {putStatus("open pipe failed");return}
 let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
 defer {try? f.close()}
 guard let payload=try? f.readToEnd(),payload.count<16384,let obj=try? JSONSerialization.jsonObject(with:payload) as? [String:Any],obj["Hostkey"] is String,obj["Password"] is String else{putStatus("input invalid");return}
 alarm(0)
 let (r,d)=getProfile()
 if r==errSecSuccess {putStatus(d==payload ? "present" : "conflict");return}
 guard r==errSecItemNotFound else {putStatus("read \(r)");return}
 var q=item
 q[kSecAttrLabel as String]="Claude C++ · 雨云固定出口"
 q[kSecValueData as String]=payload
 q[kSecAttrSynchronizable as String]=false
 let s=SecItemAdd(q as CFDictionary,nil)
 guard s==errSecSuccess else {putStatus("save \(s)");return}
 let (res,data)=getProfile()
 putStatus(res==errSecSuccess && data==payload ? "ready" : "verify \(res)")
}
_ = SecKeychainSetUserInteractionAllowed(false)
if CommandLine.arguments.dropFirst().first=="--enrol" {enroll();exit(0)}
if CommandLine.arguments.dropFirst().first=="--erase-profile" {
 let r=SecItemDelete(item as CFDictionary)
 print("removed \(r==errSecSuccess || r==errSecItemNotFound)");exit(0)
}
let childURL=Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/MiniTransport")
guard let bytes=try? Data(contentsOf:childURL),SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined()==engineDigest else{fail("integrity")}
let (r,secret)=getProfile()
guard r==errSecSuccess,let secret=secret else{fail("keychain")}
let child=Process(),channel=Pipe()
child.executableURL=childURL
child.environment=["HOME":home.path,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8"]
child.standardInput=channel
child.standardOutput=FileHandle.standardOutput
child.standardError=FileHandle.nullDevice
child.terminationHandler={_ in exit(0)}
do{try child.run();try channel.fileHandleForWriting.write(contentsOf:secret)}
catch{fail("exec")}
while let line=readLine(){
 if !["reconnect","stats","download","stop","offline","enableDesktop","disableDesktop","dropTest"].contains(line){continue}
 try? channel.fileHandleForWriting.write(contentsOf:Data((line+"\n").utf8))
 if line=="stop"{break}
}
try? channel.fileHandleForWriting.close()
if child.isRunning{child.terminate()}

