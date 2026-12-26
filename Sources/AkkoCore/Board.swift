import Foundation
import CHID

public struct Issue: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct USB: Equatable {
    public var boards: Int
    public var loaders: Int
    public var port: UInt32
    public var loaderPort: UInt32
    public var revision: UInt32
    public var identity: UInt64
    public var loaderIdentity: UInt64

    public init(boards: Int, loaders: Int, port: UInt32, loaderPort: UInt32, revision: UInt32 = 0, identity: UInt64 = 0, loaderIdentity: UInt64 = 0) {
        self.boards = boards; self.loaders = loaders; self.port = port; self.loaderPort = loaderPort
        self.revision = revision; self.identity = identity; self.loaderIdentity = loaderIdentity
    }
    public static func scan() -> USB {
        let d = akko_devices()
        return USB(boards: Int(d.keyboards), loaders: Int(d.bootloaders), port: d.port,
                   loaderPort: d.dfu_port, revision: d.version, identity: d.registry_id, loaderIdentity: d.dfu_id)
    }
    public var connected: Bool { boards == 1 && port != 0 && identity != 0 }
    public func checkLoader(on expected: UInt32) throws {
        guard boards == 0, loaders == 1, loaderIdentity != 0, expected != 0, loaderPort == expected else {
            throw Issue("Connect only the 5075B bootloader on its original USB port.")
        }
    }
}

public struct Light: Equatable, Codable {
    public var brightness: UInt8
    public var effect: UInt8
    public var speed: UInt8
    public var hue: UInt8
    public var saturation: UInt8
    public init(brightness: UInt8 = 255, effect: UInt8 = 0, speed: UInt8 = 128, hue: UInt8 = 180, saturation: UInt8 = 255) {
        self.brightness = brightness; self.effect = effect; self.speed = speed
        self.hue = hue; self.saturation = saturation
    }
    var fields: [[UInt8]] { [[brightness], [effect], [speed], [hue, saturation]] }
}

/// Read from the controller. A backup cannot confer support for an extension.
public struct CustomFirmwareStatus: Codable, Equatable {
    public static let releaseName = "Custom Firmware 1.0"
    // The status packet version is independent of the firmware release name.
    public let protocolVersion: UInt8
    public let pressMS: UInt8
    public let releaseMS: UInt8
    public internal(set) var slot: UInt8
    public let recording: Bool
    public var name: String { Self.releaseName }

    private enum CodingKeys: String, CodingKey {
        case protocolVersion = "version"
        case pressMS, releaseMS, slot, recording
    }
}

public struct Profile: Codable, Equatable {
    public var model = "342D:E4D7"
    public var format = 1
    public var revision: UInt32
    public var firmware: UInt32
    public var keys: [UInt16]
    public var knob: [UInt16]?
    public var main: Light
    public var side: Light?
    public var sleep: UInt8?
    public var debounce: UInt8?
    public var colors: [UInt16]
    public var macroCount: Int
    public var macroData: [UInt8]
    public var nkro: Bool? = nil
    public internal(set) var customFirmware: CustomFirmwareStatus? = nil

    // Keep format 1 profiles readable in both directions, including the active slot.
    private enum CodingKeys: String, CodingKey {
        case model, format, revision, firmware, keys, knob, main, side, sleep, debounce
        case colors, macroCount, macroData, nkro
        case customFirmware = "reliability"
    }

    public var layers: Int { keys.count / 90 }
    public var slots: Int { colors.count / 90 }
    public static let sleepOptions = ["Never", "1 minute", "3 minutes", "5 minutes", "10 minutes", "20 minutes", "30 minutes", "Keyboard default"]
    public static let layerNames = ["Windows", "Win Fn", "Mac", "Mac Fn", "System"]
    public var macroBytesUsed: Int { (try? macros().reduce(0) { $0 + $1.count + 1 }) ?? macroData.count }
    public func macros() throws -> [[UInt8]] {
        var items = [[UInt8]]()
        var start = 0
        for index in macroData.indices where macroData[index] == 0 {
            items.append(Array(macroData[start..<index]))
            start = index + 1
            if items.count == macroCount { return items }
        }
        if macroCount == 0 { return [] }
        throw Issue("The macro buffer has an incomplete entry. Save a backup before editing it.")
    }
    public mutating func setMacro(_ index: Int, bytes: [UInt8]) throws {
        var entries = try macros()
        guard entries.indices.contains(index), !bytes.contains(0) else { throw Issue("Invalid macro.") }
        entries[index] = bytes
        let data: [UInt8] = entries.flatMap { $0 + [UInt8(0)] }
        guard data.count <= macroData.count else {
            throw Issue("The macros exceed the keyboard’s capacity by \(data.count - macroData.count) bytes.")
        }
        macroData = data + Array(repeating: 0, count: macroData.count - data.count)
    }

    public func validate(against device: Profile) throws {
        guard model == "342D:E4D7", format == 1, device.model == model, device.format == format,
              revision == device.revision, firmware == device.firmware, layers == 5,
              keys.count == 450, keys.count == device.keys.count, knob?.count == device.knob?.count,
              (side == nil) == (device.side == nil), (sleep == nil) == (device.sleep == nil),
              (debounce == nil) == (device.debounce == nil), (nkro == nil) == (device.nkro == nil),
              customFirmware == device.customFirmware,
              macroCount == device.macroCount, macroData.count == device.macroData.count,
              colors.count == device.colors.count, colors.count <= 360, colors.count % 90 == 0 else {
            throw Issue("This profile does not match the connected board and firmware. Load a matching 5075B VIA backup.")
        }
        guard (sleep ?? 0) <= 7, (1...20).contains(debounce ?? 5),
              main.effect <= 45 || main.effect == device.main.effect,
              (side?.effect ?? 0) <= (device.stockLayout ? 42 : 41) || side?.effect == device.side?.effect else {
            throw Issue("The profile contains an out-of-range setting.")
        }
        if macroData != device.macroData {
            guard macroData.last == 0 else { throw Issue("The macro buffer is incomplete.") }
            for bytes in try macros() { try Macro.validate(bytes) }
        }
    }
    public func differences(from other: Profile) -> [String] {
        var changes = [String]()
        let kc = zip(keys, other.keys).filter(!=).count
        if kc > 0 { changes.append("\(kc) key" + (kc == 1 ? "" : "s")) }
        if knob != other.knob { changes.append("Knob") }
        if main != other.main { changes.append("Backlight") }
        if side != other.side { changes.append("Sidelights") }
        if colors != other.colors { changes.append("Per-key colors") }
        if macroData != other.macroData { changes.append("Macros") }
        if sleep != other.sleep { changes.append("Sleep") }
        if nkro != other.nkro { changes.append(nkro == true ? "N-key rollover" : "6-key rollover") }
        if debounce != other.debounce { changes.append("Debounce") }
        if customFirmware != other.customFirmware { changes.append("Firmware or color slot") }
        return changes
    }

    public mutating func stageBatterySaver() {
        guard sleep != nil else { return }
        sleep = 1
        main.effect = 0
        side?.effect = 0
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public enum Macro {
    // Use printable text plus explicit commands. Always preserve unknown bytes on display.
    public static func describe(_ bytes: [UInt8]) -> String {
        var text = "", i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 1, i + 2 < bytes.count {
                let cmd = Int(bytes[i+1])
                if (1...3).contains(cmd) {
                    let name = ["", "tap", "down", "up"][cmd]
                    text += String(format: "{%@ %02X}", name, bytes[i+2])
                    i += 3; continue
                } else if cmd == 4, let end = bytes[(i+2)...].firstIndex(of: 124),
                          let ms = String(bytes: bytes[(i+2)..<end], encoding: .ascii), Int(ms) != nil {
                    text += "{wait \(ms)}"; i = end+1; continue
                }
            }
            if b == 123 { text += "{{" }
            else if (32...126).contains(b) || b == 10 || b == 9 { text.unicodeScalars.append(UnicodeScalar(b)) }
            else { text += String(format: "{byte %02X}", b) }
            i += 1
        }
        return text
    }
    public static func encode(_ text: String) throws -> [UInt8] {
        var result = [UInt8]()
        var raw = text[...]
        while let char = raw.first {
            raw = raw.dropFirst()
            if char != "{" {
                guard let b = char.asciiValue, b != 0 else { throw Issue("Use ASCII text or QMK key commands.") }
                result.append(b); continue
            }
            if raw.first == "{" { raw = raw.dropFirst(); result.append(123); continue }
            guard let end = raw.firstIndex(of: "}") else { throw Issue("Close each command with } or type {{ for a literal brace.") }
            let parts = raw[..<end].split(separator: " ")
            raw = raw[raw.index(after: end)...]
            guard parts.count == 2 else { throw Issue("Use a command such as {tap 28} or {wait 100}.") }
            if parts[0] == "wait", let ms = Int(parts[1]), (0...9999).contains(ms), parts[1].count <= 4 {
                result += [1,4] + Array(parts[1].utf8) + [124]
            } else if let key = UInt8(parts[1], radix: 16), key > 0,
                      let cmd = ["byte","tap","down","up"].firstIndex(of: String(parts[0])) {
                if cmd > 0 { result += [1,UInt8(cmd)] }
                result.append(key)
            } else { throw Issue("Use a two-digit nonzero hex key or a delay of 0–9999 ms.") }
        }
        try validate(result)
        return result
    }
    public static func validate(_ data: [UInt8]) throws {
        var i = 0
        while i < data.count {
            if data[i] == 1 {
                guard i+2 < data.count else { throw Issue("Incomplete macro action.") }
                switch data[i+1] {
                case 1...3: i += 3
                case 4:
                    guard let end = data[(i+2)...].firstIndex(of: 124), (1...4).contains(end-i-2),
                          data[(i+2)..<end].allSatisfy({ (48...57).contains($0) }) else { throw Issue("Invalid delay.") }
                    i = end+1
                default: throw Issue("Unknown macro action.")
                }
            } else {
                guard data[i] > 0 && data[i] < 128 else { throw Issue("Invalid macro text.") }
                i += 1
            }
        }
    }
}
