// Run the actual application updater with a simulated USB transport.
// It cannot open a device. All flash contents stay in memory or temporary files.
import Foundation
@testable import AkkoCore

let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let original = try Firmware(url:URL(fileURLWithPath:CommandLine.arguments[1]))
let installer = try Firmware(url:URL(fileURLWithPath:CommandLine.arguments[2]))
let image = try Data(contentsOf:root.appendingPathComponent(".build/custom/readback.bin"))
precondition(original.revision == 2 && installer.revision == original.revision)
precondition(installer.customFirmwareName == "Custom Firmware 1.0")
precondition(original.digest == FactoryLayout.knownDigest)
let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
defer { try? FileManager.default.removeItem(at:temporary) }

var flash = original.data
var corrupt = false
var resets = 0
let simulated = USB(boards:0,loaders:1,port:0,loaderPort:23,loaderIdentity:280)
let app = Updater(run:{ args in
    switch args[0] {
    case "-l": return "Found DFU: [0x342D:0xDFA0] ver=0x0100"
    case "-U":
        try flash.write(to:URL(fileURLWithPath:args[1]))
        return "Upload successed!"
    case "-D":
        let bytes = try Data(contentsOf:URL(fileURLWithPath:args[1]))
        precondition(bytes.count%256==0 && bytes.count<=flash.count)
        for start in stride(from:0,to:bytes.count,by:256) {
            let page = start..<start+256
            flash.replaceSubrange(page,with:bytes[page])
        }
        if corrupt { flash[0x14000] ^= 1 }
        return "Download completed!"
    case "-R": resets += 1; return "Reset device completed!"
    default: fatalError("Unknown command")
    }
},scan:{simulated})

func install(_ file:Firmware,_ name:String) throws {
    let save = temporary.appendingPathComponent(name+".bin")
    let prior = flash
    try app.install(file,port:23,backupURL:save,expectedRevision:2) { _ in }
    let backup = try Data(contentsOf:save)
    precondition(backup == prior)
}
try install(installer,"Before update")
precondition(flash==image && resets==1)
let installed = try Firmware(data:flash,name:"Installed image")
precondition(installed.customFirmwareName == installer.customFirmwareName)
let shortImage = try Firmware(data:Data(original.data.prefix(0x14000)),name:"Incomplete rollback")
do {
    try install(shortImage,"Before incomplete rollback")
    fatalError("Allowed a rollback that would leave custom code in flash")
} catch let issue as Issue {
    precondition(issue.message.contains("short installer") && flash == image && resets == 1)
}
let rollback = try Firmware(url:temporary.appendingPathComponent("Before update.bin"))
try install(rollback,"Before rollback")
precondition(flash==original.data && resets==2)
corrupt = true
do {
    try install(installer,"Before interrupted update")
    fatalError("Missed bad verification")
} catch let recovery as Updater.Recovery {
    precondition(resets==2 && recovery.matches(simulated))
    corrupt = false
    try app.restore(recovery) { _ in }
}
precondition(flash==original.data && resets==3)
flash[0x11000] ^= 1
let unknown = flash
do {
    try install(installer,"Before rejected source")
    fatalError("Accepted an unrecognized source with the same USB revision")
} catch let issue as Issue {
    precondition(issue.message.contains("different controller image") && flash == unknown && resets == 3)
}
print("PASS  \(installer.name) · simulated upgrade from stock, full rollback and failed-write recovery")
