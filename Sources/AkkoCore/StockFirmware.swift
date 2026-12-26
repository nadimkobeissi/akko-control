import Foundation

/// Extract only configuration tables from the user's own verified backup. No firmware is bundled.
public struct FactoryLayout {
    public static let knownDigest = "862b60b79aec7d8dc56c9dcd18e3c91bab334e64c3d891ad4b64503baa7b28a1"
    public static let buildDate = "26 Nov 2024"
    public let keys: [UInt16]
    public let knob: [UInt16]
    public let colors: [UInt16]

    public init?(image: Firmware) {
        guard image.data.count == Firmware.capacity, image.revision == 2,
              image.digest == Self.knownDigest else { return nil }
        let bytes = [UInt8](image.data)
        func words(_ offset: Int, _ count: Int) -> [UInt16] {
            (0..<count).map { i in
                let pos = offset + 2*i
                return UInt16(bytes[pos]) | UInt16(bytes[pos + 1]) << 8
            }
        }
        keys = words(0x120A6,450)
        // The compiled encoder table stores clockwise first. VIA uses index 0 for counterclockwise.
        let directions = words(0x12092,10)
        knob = directions.indices.map { directions[$0 ^ 1] }
        colors = words(0x1242A,360)
    }

    public func restoring(_ original: Profile, layers: Set<Int>, includeKeys: Bool,
                          includeDial: Bool, includeColors: Bool) throws -> Profile {
        guard original.stockLayout, layers.allSatisfy({ (0..<5).contains($0) }) else {
            throw Issue("The factory tables require a matching 5075B VIA firmware layout.")
        }
        var result = original
        for layer in layers {
            if includeKeys {
                let r = layer*90..<(layer+1)*90
                result.keys[r] = keys[r]
            }
            if includeDial {
                let r = layer*2..<(layer+1)*2
                result.knob?[r] = knob[r]
            }
        }
        if includeColors { result.colors = colors }
        try result.validate(against:original)
        return result
    }
}

public extension Profile {
    // A compatible layout is not proof of the live flash digest. Keep that distinction in the UI.
    var stockLayout: Bool {
        model == "342D:E4D7" && revision == 2 && firmware == 0 && debounce == nil &&
        keys.count == 450 && knob?.count == 10 && colors.count == 360 &&
        macroCount == 16 && macroData.count == 2398 && side != nil && sleep != nil
    }
    var sleepLabels: [String] {
        var labels = Self.sleepOptions
        if stockLayout { labels[7] = "2 minutes (default)" }
        return labels
    }

    /// Older backups predate our rollover control. Preserve the current value on import.
    func forImport(on device: Profile) throws -> Profile {
        var p = self
        p.customFirmware = device.customFirmware
        if p.nkro == nil { p.nkro = device.nkro }
        try p.validate(against:device)
        return p
    }

    /// Only a profile actually displaying per-key colors carries a slot selection.
    func slotToRestore(on device: Profile) -> Int? {
        guard main.effect == 45, let slot = customFirmware?.slot, let live = device.customFirmware,
              Int(slot) < device.slots, slot != live.slot else { return nil }
        return Int(slot)
    }

    func differencesAfterDFU(on device: Profile) throws -> [String] {
        var changes = try forImport(on:device).differences(from:device)
        if let n = slotToRestore(on:device) { changes.append("Color slot \(n + 1)") }
        return changes
    }
}

/// One transient VIA switch matrix sample. No OS keyboard events are tapped.
public struct MatrixSample: Equatable, Sendable {
    public let pressed: Set<Int>

    init(_ response: [UInt8]) throws {
        guard response.count == 32, response.prefix(3) == [2,3,0] else {
            throw Issue("This keyboard did not return a switch matrix.")
        }
        var result = Set<Int>()
        for row in 0..<6 {
            let p = 3 + row*2
            let bits = UInt16(response[p]) << 8 | UInt16(response[p+1])
            guard bits & 0x8000 == 0 else { throw Issue("Unexpected switch matrix width.") }
            for column in 0..<15 where bits & (1 << column) != 0 {
                result.insert(row*15 + column)
            }
        }
        pressed = result
    }
}

public enum SideEffects {
    public static let names: [String] = {
        var labels = ["Off","Solid color"]
        for (name,n) in [("Breathing",4),("Rainbow mood",3),("Rainbow swirl",6),
                         ("Snake",6),("Knight",3),("Christmas",1),("Gradient",10),
                         ("RGB test",1),("Alternating",1),("Twinkle",6)] {
            for i in 1...n { labels.append(n == 1 ? name : "\(name) \(i)") }
        }
        return labels
    }()

    /// The sidelight animation scheduler selects an interval from the effect index.
    public static func interval(_ index: UInt8) -> Int? {
        let n = Int(index)
        switch n {
        case 2...5: return [30,20,10,5][n-2]
        case 6...8: return [120,60,30][n-6]
        case 9...14: return [100,50,20][(n-9)/2]
        case 15...20: return [100,50,20][(n-15)/2]
        case 21...23: return [127,63,31][n-21]
        case 24: return 40
        case 35: return 1024
        case 36: return 500
        case 37...42: return [30,15,5][(n-37)%3]
        default: return nil
        }
    }
}
