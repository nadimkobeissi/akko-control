/// Physical key legends stay the same when a user remaps a base layer.
/// The stock positions and codes come from the 5075B VIA USB 0002 keymap.
public struct ShortcutGuide {
    public struct Entry: Equatable {
        public let keys: [String]
        public let code: UInt16
        public let title: String
        public let detail: String
        public let moved: Bool

        init(_ keys: [String], _ code: UInt16, _ title: String = "", _ detail: String = "", moved: Bool = false) {
            self.keys = keys
            self.code = code
            self.title = title
            self.detail = detail
            self.moved = moved
        }
    }

    static let legends = [
        "Esc","F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12","Delete","Dial",
        "\u{60} ~","1","2","3","4","5","6","7","8","9","0","−","=","Backspace","Home",
        "Tab","Q","W","E","R","T","Y","U","I","O","P","[","]","\\","PgUp",
        "Caps","A","S","D","F","G","H","J","K","L",";","'","","Enter","PgDn",
        "Left Shift","","Z","X","C","V","B","N","M",",",".","/","Right Shift","↑","End",
        "Left Ctrl","Left Win","Left Alt","","","","Space","","","Right Alt","Fn","Right Ctrl","←","↓","→"
    ]

    public let fn: String?
    public let connections: [Entry]
    public let keyboard: [Entry]
    public let lighting: [Entry]
    public let audio: [Entry]
    public let dial: [Entry]
    public let functions: [Entry]
    public let macTopRow: [Entry]
    public let other: [Entry]
    public let system: [Entry]

    public init(mac: Bool, profile: Profile?) {
        self.init(mac: mac, keys: profile?.keys, knob: profile?.knob, extended: profile?.debounce != nil)
    }

    init(mac: Bool, keys: [UInt16]? = nil, knob: [UInt16]? = nil, extended: Bool = false) {
        let base = mac ? 2 : 0
        let layer = base + 1
        let positions = Self.legends.indices.filter { !Self.legends[$0].isEmpty }
        func code(_ layer: Int, _ pos: Int) -> UInt16? {
            let index = 90 * layer + pos
            guard let keys, keys.indices.contains(index) else { return nil }
            return keys[index]
        }
        func find(_ value: UInt16, at original: Int, in layer: Int, excluding held: [Int] = []) -> Int? {
            if keys == nil { return original }
            if !held.contains(original), code(layer, original) == value { return original }
            return positions.first { !held.contains($0) && code(layer, $0) == value }
        }

        let trigger = find(0x5220 + UInt16(layer), at: 85, in: base)
        let prefix = trigger.map { [$0] } ?? []
        fn = trigger.map { Self.legends[$0] }
        var used = Set<Int>()
        func shortcut(_ value: UInt16, _ original: Int, _ title: String, _ detail: String = "") -> Entry {
            guard let trigger, let pos = find(value, at: original, in: layer, excluding: prefix) else {
                return Entry([], value, title, detail)
            }
            used.insert(pos)
            return Entry([Self.legends[trigger], Self.legends[pos]], value, title, detail, moved: pos != original)
        }

        connections = [
            shortcut(0x7e00, 33, "Bluetooth 1", "Akko 5075-1"),
            shortcut(0x7e01, 34, "Bluetooth 2", "Akko 5075-2"),
            shortcut(0x7e02, 35, "Bluetooth 3", "Akko 5075-3"),
            shortcut(extended ? 0x7e03 : 0x7e05, 36, "2.4 GHz", "USB receiver"),
            shortcut(extended ? 0x7e04 : 0x7e06, 37, "USB", "Data cable")
        ]
        var controls = [
            shortcut(extended ? 0x7e0a : 0x7e07, 81, "Battery level", "Hold in wireless mode"),
            shortcut(extended ? 0x7e0b : 0x7e20, 32, "Swap WASD and arrows"),
            shortcut(0x7013, 66, "Toggle N-key rollover"),
            shortcut(extended ? 0x7e0e : 0x7e21, 86, "Switch Ctrl / Menu", "Hold 3 s"),
            shortcut(0x49, 38, "Insert"),
            shortcut(0x46, 40, "Print Screen"),
            shortcut(0xb2, 64, "Calculator")
        ]
        if !mac { controls.append(shortcut(0x700b, 76, "Lock or unlock Windows key")) }
        keyboard = controls
        lighting = [
            shortcut(0x7820, 54, "Backlight on or off"),
            shortcut(0x7821, 13, "Next backlight effect"),
            shortcut(0x7827, 73, "Brighter"),
            shortcut(0x7828, 88, "Dimmer"),
            shortcut(0x7825, 87, "Next color"),
            shortcut(0x7826, 89, "Previous color"),
            shortcut(0x782a, 26, "Slower animation"),
            shortcut(0x7829, 27, "Faster animation"),
            shortcut(0x7e09, 75, "Next sidelight effect")
        ]

        audio = [shortcut(0xa8, 68, "Mute"), shortcut(0xaa, 69, "Volume down"), shortcut(0xa9, 70, "Volume up")]
        if mac {
            let row = (1...12).map { shortcut(UInt16(0x39 + $0), $0, "F\($0)") }
            if let trigger, row.allSatisfy({ !$0.moved && !$0.keys.isEmpty }) {
                functions = [Entry([Self.legends[trigger], "F1–F12"], 0x3a, "Send F1–F12")]
            } else {
                functions = row
            }
            // Group the stock media keys, but describe individual keys on a customized row.
            let top: [UInt16] = [0xbe, 0xbd, 0xc1, extended ? 0x7e0d : 0x7e1f, 1, 1, 0xac, 0xae, 0xab, 0xa8, 0xaa, 0xa9]
            if keys == nil || top.indices.allSatisfy({ code(base, $0 + 1) == top[$0] }) {
                macTopRow = [
                    Entry(["F1–F2"], 0xbe, "Display brightness"), Entry(["F3"], 0xc1, "Mission Control"),
                    Entry(["F4"], top[3], "Siri"), Entry(["F7–F9"], 0xac, "Playback"),
                    Entry(["F10–F12"], 0xa8, "Mute and volume")
                ]
            } else {
                macTopRow = (1...12).compactMap { pos in
                    guard let value = code(base, pos), value > 1 else { return nil }
                    return Entry([Self.legends[pos]], value)
                }
            }
        } else {
            macTopRow = []
            functions = [
                shortcut(0xb3, 1, "This PC"), shortcut(0xb1, 2, "Mail"),
                shortcut(0xb4, 3, "Search"), shortcut(0xb5, 4, "Browser home"),
                shortcut(0xaf, 5, "Media player"), shortcut(0xae, 6, "Play or pause"),
                shortcut(0xac, 7, "Previous track"), shortcut(0xab, 8, "Next track")
            ]
        }

        var service = [shortcut(0x7c03, 15, "Factory reset", "Hold 3 s")]
        if let trigger, let shift = find(0x5224, at: 72, in: layer, excluding: prefix) {
            used.insert(shift)
            let held = [trigger, shift]
            func systemKey(_ value: UInt16, _ original: Int, _ title: String) {
                if let pos = find(value, at: original, in: 4, excluding: held) {
                    service.append(Entry((held + [pos]).map { Self.legends[$0] }, value, title,
                                         moved: shift != 72 || pos != original))
                }
            }
            systemKey(0x7c00, 0, "Enter DFU")
            if !extended { systemKey(0x7e55, 34, "Reserved radio command") }
        }
        let serviceCodes: Set<UInt16> = [0x7c00, 0x7c01, 0x7c03, 0x7e55]
        // A transparent dial press inherits its base action. VIA reports turns separately.
        var dialActions: [Entry] = []
        if let trigger {
            let hold = Self.legends[trigger]
            func addDial(_ label: String, _ value: UInt16, base: UInt16) {
                let resolved = value == 1 ? base : value
                let item = Entry(resolved == base ? [label] : [hold, label], resolved)
                if serviceCodes.contains(resolved) { service.append(item) }
                else { dialActions.append(item) }
            }
            if trigger != 14 && !used.contains(14) {
                addDial("Press dial", code(layer, 14) ?? 1, base: code(base, 14) ?? 0xa8)
                used.insert(14)
            }
            for (i, label) in ["Dial ↺", "Dial ↻"].enumerated() {
                let index = layer * 2 + i
                if let knob, knob.indices.contains(index) {
                    addDial(label, knob[index], base: knob[base * 2 + i])
                } else if keys == nil {
                    addDial(label, 1, base: i == 0 ? 0xaa : 0xa9)
                }
            }
        }
        dial = dialActions

        // Keep duplicate and user-added shortcuts visible without exposing macro contents.
        var custom: [Entry] = []
        if let trigger {
            for pos in positions where pos != trigger && !used.contains(pos) {
                guard let value = code(layer, pos), value > 1 else { continue }
                let item = Entry([Self.legends[trigger], Self.legends[pos]], value)
                if serviceCodes.contains(value) { service.append(item) }
                else { custom.append(item) }
            }
        }
        other = custom
        system = service
    }
}
