import Foundation
import CHID

/// A session is synchronous. All IOKit operations run on the caller's single background thread.
public final class VIA {
    typealias Bytes = [UInt8]
    private let exchange: (Bytes) throws -> Bytes
    private let revision: UInt32
    private let writable: Bool
    init(revision: UInt32, writable: Bool, exchange: @escaping (Bytes) throws -> Bytes) {
        self.revision = revision
        self.writable = writable
        self.exchange = exchange
    }

    public static func connected<T>(_ usb: USB, writing: Bool = false, perform: (VIA) throws -> T) throws -> T {
        guard usb.connected, USB.scan() == usb else { throw Issue("The USB connection changed. Reconnect and reload the keyboard.") }
        guard let h = akko_open(usb.port) else { throw Issue("Couldn’t open the VIA interface. Close other keyboard utilities and retry.") }
        defer { akko_close(h) }
        let board = VIA(revision: usb.revision, writable: writing) { request in
            var data = Bytes(repeating: 0, count: 32)
            let rc = akko_exchange(h, request, &data)
            guard rc == 0 else { throw Issue(rc == -1 ? "Keyboard timed out. Check the cable and reload." : "USB communication failed (\(rc)).") }
            return data
        }
        guard USB.scan() == usb else { throw Issue("The keyboard changed while connecting.") }
        return try perform(board)
    }

    private func request(_ packet: Bytes, echo: Int = 1, optional: Bool = false) throws -> Bytes {
        guard let cmd = packet.first, packet.count <= 32,
              [1,2,4,8,12,13,14,17,18,20].contains(cmd) ||
              (revision == 2 && packet == [0x21,0]) ||
              (writable && revision == 2 && (packet == [0x21,1,0] || packet == [0x21,1,1] || packet == [0x0B])) ||
              (writable && [5,7,9,15,21].contains(cmd)) else { throw Issue("Unsupported request.") }
        let response = try exchange(packet + Bytes(repeating: 0, count: 32-packet.count))
        guard response.count == 32 else { throw Issue("Incomplete VIA report.") }
        if response[0] == 255, optional { return [] }
        guard response.prefix(echo) == packet.prefix(echo) else {
            throw Issue(String(format: "Unexpected VIA reply for command 0x%02X. Reload and retry.", cmd))
        }
        return response
    }
    private func addr(_ n: Int) -> Bytes { [UInt8(n >> 8),UInt8(n & 255)] }
    private func pair(_ data: Bytes, _ at: Int) -> UInt16 { UInt16(data[at]) << 8 | UInt16(data[at+1]) }
    private func readBuffer(_ cmd: UInt8, _ length: Int) throws -> Bytes {
        var bytes = Bytes()
        for start in stride(from: 0, to: length, by: 28) {
            let count = min(28, length-start)
            let r = try request([cmd] + addr(start) + [UInt8(count)], echo: 4)
            bytes.append(contentsOf: r[4..<(4+count)])
        }
        return bytes
    }
    private func light(_ channel: UInt8) throws -> Light? {
        let v = try request([8,channel,1], echo: 3, optional: true)
        guard !v.isEmpty else { return nil }
        let effect = try request([8,channel,2], echo: 3)
        let speed = try request([8,channel,3], echo: 3)
        let hs = try request([8,channel,4], echo: 3)
        return Light(brightness: v[3], effect: effect[3], speed: speed[3], hue: hs[3], saturation: hs[4])
    }
    private static let token: Bytes = [0x41,0x4B,0x44,1]
    private func debounce() throws -> UInt8? {
        let r = try request([8,0,0xA7], echo: 3, optional: true)
        guard !r.isEmpty, Array(r[3...6]) == Self.token, (1...20).contains(r[7]) else { return nil }
        return r[7]
    }
    private func customFirmware() throws -> CustomFirmwareStatus? {
        let r = try request([8,0,0xA8], echo: 3, optional: true)
        guard !r.isEmpty, Array(r[3...6]) == [0x41,0x4B,0x52,3] else { return nil }
        guard r[7] == 5, r[8] == 8, r[9] < 4, r[10] < 2 else {
            throw Issue("Invalid \(CustomFirmwareStatus.releaseName) status. Reload the keyboard before editing.")
        }
        return CustomFirmwareStatus(protocolVersion:r[6], pressMS:r[7], releaseMS:r[8], slot:r[9], recording:r[10] == 1)
    }
    private func palette(count: Int) throws -> [UInt16] {
        var result = [UInt16]()
        for offset in stride(from: 0, to: count * 180, by: 26) {
            let size = min(26, count * 180 - offset)
            let r = try request([8,0,4] + addr(offset) + [UInt8(size)], echo: 6, optional: true)
            if r.isEmpty { return [] }
            for j in stride(from: 6, to: 6 + size, by: 2) { result.append(UInt16(r[j]) | UInt16(r[j+1]) << 8) }
        }
        return result
    }

    public func read() throws -> Profile {
        guard try pair(request([1]),1) == 12, try request([17])[1] == 5 else {
            throw Issue("This app supports the five-layer 5075B VIA using protocol 12.")
        }
        let version = try request([2,4], echo: 2)
        let firmware = version[2...5].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let map = try readBuffer(18,900)
        let keys = stride(from: 0, to: 900, by: 2).map { pair(map,$0) }
        var knob = [UInt16]()
        for i in 0..<10 {
            let r = try request([20,UInt8(i/2),0,UInt8(i%2)], echo: 4, optional: true)
            if r.isEmpty { break }
            knob.append(pair(r,4))
        }
        guard let main = try light(3) else { throw Issue("No RGB matrix found on the keyboard.") }
        let side = try light(2)
        let sleep = try request([8,0,1], echo: 3, optional: true)
        let count = try request([8,0,2], echo: 3, optional: true)
        let slots = !count.isEmpty && count[3] == 4 ? 4 : 0
        let macros = Int(try request([12])[1])
        let length = Int(try pair(request([13]),1))
        guard (1...32).contains(macros), (macros...8192).contains(length) else { throw Issue("Unexpected macro storage size.") }
        var profile = try Profile(revision: revision, firmware: firmware, keys: keys, knob: knob.count == 10 ? knob : nil,
                           main: main, side: side, sleep: !sleep.isEmpty && sleep[3] < 8 ? sleep[3] : nil,
                           debounce: debounce(), colors: palette(count: slots), macroCount: macros, macroData: readBuffer(14,length))
        if profile.stockLayout {
            profile.customFirmware = try customFirmware()
            let mode = try request([0x21,0],echo:2,optional:true)
            if !mode.isEmpty, mode[2] <= 1 { profile.nkro = mode[2] == 1 }
        }
        return profile
    }

    public func switches() throws -> MatrixSample {
        try MatrixSample(request([2,3,0],echo:3))
    }

    /// The stock VIA command enters the bootloader by a different path from the physical shortcut.
    public func enterBootloader(matching saved: Profile, reference: FactoryLayout) throws {
        guard writable, saved.stockLayout, saved.nkro != nil, try read() == saved else {
            throw Issue("The keyboard changed or has an unrecognized layout. Reload and prepare again.")
        }
        let result = try request([0x0B])
        guard result[1] == 1 else { throw Issue("The keyboard did not acknowledge DFU mode.") }
    }

    /// An echo only means that VIA dispatched the command. Repeat a setter once
    /// if a separate read still shows the original value. Never replay a timeout,
    /// conflicting edit, toggle, DFU request or other action.
    @discardableResult
    private func assign(_ name: String, write: Bytes, read: Bytes, from original: Bytes,
                        to value: Bytes, alternatives: [Bytes] = [], receipt: Int? = nil) throws -> Bytes {
        for attempt in 0...1 {
            let ack = try request(write + value, echo: write.count)
            let result = try request(read, echo: read.count)
            let actual = Array(result[read.count..<(read.count + value.count)])
            if alternatives.isEmpty ? actual == value : alternatives.contains(actual) {
                if let receipt, ack[receipt] != 0xAC {
                    throw Issue("The keyboard changed \(name) but could not confirm storage. Reload and check after restarting.")
                }
                return actual
            }
            if actual != original || attempt == 1 { break }
        }
        throw Issue("Couldn’t verify \(name). Reload the keyboard to review any partial changes.")
    }

    private func writeMacros(_ data: Bytes, original: Bytes) throws {
        func chunk(_ n: Int, _ part: Bytes, _ previous: Bytes) throws {
            let header = addr(n) + [UInt8(part.count)]
            try assign("macro storage at byte \(n)", write:[15] + header, read:[14] + header, from:previous, to:part)
        }
        // QMK ignores the buffer while its last byte is nonzero. Confirm the
        // marker before changing any content and the full buffer before activation.
        let last = data.count-1
        if original[last] != 255 { try chunk(last,[255],[original[last]]) }
        for offset in stride(from: 0, to: last, by: 28) {
            let range = offset..<min(offset+28,last)
            if data[range] != original[range] {
                try chunk(offset,Array(data[range]),Array(original[range]))
            }
        }
        guard try readBuffer(14,data.count) == Array(data.dropLast()) + [255] else {
            throw Issue("Macro verification failed. Macros remain disabled. Reload and restore your backup.")
        }
        try chunk(last,[0],[255])
    }

    private func brightnessReadbacks(_ value: UInt8, channel: UInt8, profile: Profile) -> [Bytes] {
        let limit = channel == 3 ? 104 : 150
        let level = Int(value) * limit / 255
        let patched = UInt8((level * 255 + limit - 1) / limit)
        if profile.customFirmware != nil { return [[patched]] }
        // The stock brightness calculation rounds down twice.
        let stock = UInt8(Int(value) * limit / (channel == 3 ? 256 : 255) * 255 / limit)
        if profile.stockLayout { return [[stock], [value]] }
        return (-4...4).map { [UInt8(clamping:Int(value) + $0)] }
    }

    /// Keep a copy of the exact accepted values, including LED quantization,
    /// for the final full-profile comparison. SAVE follows the separate read.
    private func stageLight(_ channel: UInt8, old: Light, new: Light, profile: Profile) throws -> Light {
        if old == new { return old }
        let name = channel == 3 ? "backlight" : "sidelights"
        var fields = old.fields
        func set(_ field: UInt8, _ bytes: Bytes) throws {
            let i = Int(field)-1
            let levels = field == 1 ? brightnessReadbacks(bytes[0], channel:channel, profile:profile) : []
            fields[i] = try assign(name, write:[7,channel,field], read:[8,channel,field],
                                   from:fields[i], to:bytes, alternatives:levels)
        }
        let hsvChanged = old.brightness != new.brightness || old.hue != new.hue || old.saturation != new.saturation
        // Off, side breathing and rainbow modes can ignore some HSV writes.
        if profile.stockLayout && hsvChanged && (old.effect == 0 || (channel == 2 && (2...14).contains(old.effect))) {
            try set(2,[1])
        } else if !profile.stockLayout && old.effect != new.effect {
            try set(2,[new.effect])
        }
        for i in [0,2,3] where fields[i] != new.fields[i] {
            try set(UInt8(i+1),new.fields[i])
        }
        if fields[1] != [new.effect] { try set(2,[new.effect]) }
        guard let result = try light(channel), result.fields == fields else {
            throw Issue("The \(name) changed during verification. Reload before saving.")
        }
        return result
    }

    private func saveLight(_ channel: UInt8, requireReceipt: Bool) throws {
        let ack = try request([9,channel], echo:2)
        if requireReceipt && ack[2] != 0xAC {
            let name = channel == 3 ? "backlight" : "sidelights"
            throw Issue("The keyboard couldn’t verify the stored \(name). Reload and check after restarting.")
        }
    }

    private func setRollover(_ enabled: Bool) throws {
        let requested: UInt8 = enabled ? 1 : 0
        _ = try request([0x21,1,requested], echo:3)
        // Custom firmware waits for the last release in the old USB report format.
        for attempt in 0...20 {
            if attempt > 0 { Thread.sleep(forTimeInterval:0.05) }
            let actual = try request([0x21,0],echo:2)[2]
            if actual == requested { return }
            if actual > 1 { break }
        }
        throw Issue("Rollover is unconfirmed. Release all keys and reload. The keyboard may apply it on key-up.")
    }

    /// Abort stale edits before any writes. Only send the actual differences, then read everything back.
    public func apply(old: Profile, new: Profile, showSlot: Int? = nil, backup: (Profile) throws -> Void) throws -> Profile {
        guard writable else { throw Issue("This session is read-only.") }
        try new.validate(against: old)
        if let n = showSlot, !(0..<new.slots).contains(n) { throw Issue("Unknown color slot.") }
        guard old != new || showSlot != nil else { return old }
        if old.customFirmware?.recording == true && (old.colors != new.colors || showSlot != nil || old.main != new.main) {
            throw Issue("Finish recording colors on the keyboard and reload before editing the backlight.")
        }
        guard try read() == old else { throw Issue("Settings changed on the keyboard. Reload before applying changes.") }
        try backup(old)
        if new.macroData != old.macroData { try writeMacros(new.macroData, original: old.macroData) }
        for i in new.keys.indices where old.keys[i] != new.keys[i] {
            let key: Bytes = [UInt8(i/90),UInt8(i%90/15),UInt8(i%15)]
            try assign("layer \(i/90 + 1), key \(i%90 + 1)", write:[5] + key, read:[4] + key,
                       from:addr(Int(old.keys[i])), to:addr(Int(new.keys[i])))
        }
        if let from = old.knob, let to = new.knob {
            for i in to.indices where to[i] != from[i] {
                let dial: Bytes = [UInt8(i/2),0,UInt8(i%2)]
                try assign("dial on layer \(i/2 + 1)", write:[21] + dial, read:[20] + dial,
                           from:addr(Int(from[i])), to:addr(Int(to[i])))
            }
        }
        if let ms = new.debounce, ms != old.debounce {
            _ = try request([7,0,0xA7] + Self.token + [ms], echo: 3)
            guard try debounce() == ms else { throw Issue("Debounce verification failed. Reload the keyboard.") }
        }
        let hasCustomFirmware = old.customFirmware != nil
        if let sleep = new.sleep, let prior = old.sleep, sleep != prior {
            try assign("wireless sleep", write:[7,0,1], read:[8,0,1], from:[prior], to:[sleep], receipt:hasCustomFirmware ? 4 : nil)
        }
        for i in new.colors.indices where new.colors[i] != old.colors[i] {
            let position: Bytes = [0,3,UInt8(i/90),UInt8(i%90/15),UInt8(i%15)]
            let a = old.colors[i], b = new.colors[i]
            try assign("color slot \(i/90 + 1), key \(i%90 + 1)", write:[7] + position, read:[8] + position,
                       from:[UInt8(a&255),UInt8(a>>8)], to:[UInt8(b&255),UInt8(b>>8)])
        }
        var target = new
        // rgbrec_show sets mode 45 but cannot enable a disabled matrix by itself.
        if showSlot != nil && old.stockLayout { target.main.effect = 45 }
        let mainChanged = target.main != old.main
        target.main = try stageLight(3,old:old.main,new:target.main,profile:old)
        if let n = showSlot {
            _ = try request([7,0,2,UInt8(n)], echo: 3)
            if hasCustomFirmware {
                target.customFirmware?.slot = UInt8(n)
                guard try customFirmware() == target.customFirmware, try light(3) == target.main else {
                    throw Issue("The keyboard didn’t confirm color slot \(n+1). Reload before saving.")
                }
            }
        }
        if mainChanged || (hasCustomFirmware && showSlot != nil) { try saveLight(3,requireReceipt:hasCustomFirmware) }
        if let from = old.side, let to = new.side, from != to {
            target.side = try stageLight(2,old:from,new:to,profile:old)
            try saveLight(2,requireReceipt:hasCustomFirmware)
        }
        if let mode = new.nkro, old.nkro != mode {
            guard old.stockLayout else { throw Issue("Rollover control unavailable.") }
            try setRollover(mode)
        }
        let snapshot = try read()
        if !old.stockLayout && showSlot != nil { target.main.effect = snapshot.main.effect }
        guard target == snapshot else {
            throw Issue("Readback differed for " + target.differences(from: snapshot).joined(separator: ", ") + ". Reload the keyboard to review.")
        }
        return snapshot
    }
}
