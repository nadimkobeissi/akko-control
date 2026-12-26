// Feed the production Swift VIA session to Thumb code over pipes. No USB device.
import Foundation
@testable import AkkoCore

func simulate(_ filename: String, custom: Bool) throws {
    let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
    let board = Process()
    board.executableURL = root.appendingPathComponent(".build/custom/.venv/bin/python")
    board.arguments = ["-B", "Firmware/custom/via_board.py", filename]
    let input = Pipe(), output = Pipe()
    board.standardInput = input
    board.standardOutput = output
    try board.run()
    defer {
        input.fileHandleForWriting.closeFile()
        board.waitUntilExit()
    }
    var commands = 0
    func exchange(_ request: [UInt8]) throws -> [UInt8] {
        precondition(request.count == 32)
        commands += 1
        try input.fileHandleForWriting.write(contentsOf:Data(request))
        let response = output.fileHandleForReading.readData(ofLength:32)
        guard response.count == 32 else { throw Issue("The simulated controller stopped responding.") }
        return Array(response)
    }
    let via = VIA(revision:2, writable:true, exchange:exchange)
    var live = try via.read()
    precondition(live.stockLayout && live.customFirmware?.name == (custom ? "Custom Firmware 1.0" : nil))
    func apply(_ draft: Profile, slot: Int? = nil) throws {
        let old = live
        var backedUp = false
        let result = try via.apply(old:old,new:draft,showSlot:slot) { copy in
            precondition(!backedUp && copy == old)
            backedUp = true
        }
        precondition(backedUp)
        live = result
    }
    func restart() throws {
        _ = try exchange([UInt8](repeating:0,count:32))
        let persisted = try via.read()
        guard live == persisted else {
            throw Issue("After restart \(live.differences(from:persisted)) differed")
        }
    }

    var draft = live
    draft.keys[67] = 4
    draft.knob?[7] = 0xA8
    try draft.setMacro(4,bytes:Macro.encode("A synthetic macro crossing a chunk boundary{tap 28}"))
    draft.nkro = false
    draft.sleep = 4
    draft.side?.effect = 9
    draft.main = Light(brightness:172,effect:3,speed:82,hue:78,saturation:184)
    draft.colors[359] = 0x2BAD
    try apply(draft)
    precondition(live.nkro == false && live.sleep == 4 && live.keys[67] == 4 && live.colors[359] == 0x2BAD)
    draft = live
    draft.nkro = true
    draft.side?.brightness = 99
    draft.side?.hue = 151
    draft.main.effect = 0
    try apply(draft)
    precondition(live.side?.hue == 151 && live.main.effect == 0)
    if custom { try restart() }
    draft = live
    draft.main.brightness = 200
    draft.main.hue = 201
    draft.side?.effect = 0
    try apply(draft,slot:3)
    precondition(live.main.effect == 45 && live.side?.effect == 0)
    if custom {
        precondition(live.customFirmware?.slot == 3)
        try restart()
        try apply(live,slot:2)
        try restart()
    }
    draft = live
    draft.stageBatterySaver()
    try apply(draft)
    precondition(live.sleep == 1 && live.side?.effect == 0 && live.main.effect == 0)
    if custom {
        try restart()
        for i in 0...45 {
            draft = live
            draft.main = Light(brightness:UInt8(255 - i * 5), effect:UInt8(i), speed:UInt8(i),
                               hue:UInt8(i * 3), saturation:UInt8(i * 4))
            draft.side?.effect = UInt8(i % 43)
            draft.side?.brightness = UInt8(i * 5)
            draft.side?.hue = UInt8(255 - i * 4)
            draft.side?.saturation = UInt8(255 - i * 3)
            try apply(draft)
            try restart()
        }
    }
    print("PASS  Swift VIA → ARM · \(URL(fileURLWithPath:filename).lastPathComponent) · \(commands) reports")
}

do {
    try simulate(CommandLine.arguments[1], custom:false)
    try simulate(CommandLine.arguments[2], custom:true)
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
