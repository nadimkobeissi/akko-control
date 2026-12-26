import XCTest
@testable import AkkoCore

final class ShortcutTests: XCTestCase {
    private var blank: [UInt16] {
        var keys = [UInt16](repeating: 1, count: 450)
        keys[85] = 0x5221
        keys[180 + 85] = 0x5223
        return keys
    }

    func testOfflineReference() {
        XCTAssertEqual(ShortcutGuide.legends.count, 90)
        XCTAssertEqual(ShortcutGuide.legends.filter { !$0.isEmpty }.count, 83)
        for mac in [true, false] {
            let guide = ShortcutGuide(mac: mac, profile: nil)
            XCTAssertEqual(guide.connections.map(\.keys), ["E","R","T","Y","U"].map { ["Fn", $0] })
            XCTAssertEqual(guide.keyboard.first?.keys, ["Fn", "Space"])
            XCTAssertEqual(guide.keyboard.first { $0.code == 0x7013 }?.keys, ["Fn","B"])
            XCTAssertEqual(guide.keyboard.contains { $0.code == 0x700b }, !mac)
            XCTAssertEqual(guide.lighting.first { $0.code == 0x7821 }?.keys, ["Fn", "Delete"])
            XCTAssertEqual(guide.functions.count, mac ? 1 : 8)
            XCTAssertEqual(guide.system.first { $0.code == 0x7c00 }?.keys, ["Fn","Right Shift","Esc"])
            XCTAssertTrue(guide.other.isEmpty)
        }
    }

    func testPhysicalLegendsAndSeparateLayers() {
        var keys = blank
        keys[90 + 33] = 0x7e00
        keys[180 + 33] = 0x04
        keys[270 + 33] = 0x7e02
        keys[270 + 45] = 0x7e00
        keys[270 + 57] = 0x7e01  // Matrix gap
        keys[270 + 37] = 0x7702
        keys[270 + 32] = 0x7e02  // Second copy
        let guide = ShortcutGuide(mac: true, keys: keys)
        XCTAssertEqual(guide.connections[0].keys, ["Fn", "Caps"])
        XCTAssertTrue(guide.connections[0].moved)
        XCTAssertTrue(guide.connections[1].keys.isEmpty)
        XCTAssertEqual(guide.connections[2].keys, ["Fn", "W"])
        XCTAssertEqual(guide.other.map(\.code), [0x7e02,0x7702])
        XCTAssertEqual(ShortcutGuide(mac: false, keys: keys).connections[0].keys, ["Fn", "E"])
    }

    func testRemappedFnAndSystemLayerPath() {
        var keys = blank
        keys[85] = 0
        keys[90 + 37] = 0x7e06
        XCTAssertNil(ShortcutGuide(mac: false, keys: keys).fn)
        keys[45] = 0x5221
        keys[90 + 45] = 0x7e00 // The trigger itself cannot also be pressed.
        keys[90 + 73] = 0x5224
        keys[360 + 3] = 0x7c00
        let guide = ShortcutGuide(mac: false, keys: keys)
        XCTAssertEqual(guide.fn, "Caps")
        XCTAssertTrue(guide.connections[0].keys.isEmpty)
        XCTAssertEqual(guide.connections[4].keys, ["Caps", "U"])
        XCTAssertEqual(guide.system.last?.keys, ["Caps","↑","F3"])
        keys[90 + 73] = 1
        XCTAssertFalse(ShortcutGuide(mac: false, keys: keys).system.contains { $0.code == 0x7c00 })
    }

    func testExtendedFirmwareAndDial() {
        var keys = blank
        keys[270 + 36] = 0x7e03
        keys[270 + 37] = 0x7e04
        keys[270 + 81] = 0x7e0a
        keys[180 + 14] = 0xae
        var knob = [UInt16](repeating: 1, count: 10)
        knob[4] = 0xaa
        knob[7] = 0x7827
        let guide = ShortcutGuide(mac: true, keys: keys, knob: knob, extended: true)
        XCTAssertEqual(guide.connections[3].keys, ["Fn","Y"])
        XCTAssertEqual(guide.connections[4].keys, ["Fn","U"])
        XCTAssertEqual(guide.keyboard[0].keys, ["Fn","Space"])
        XCTAssertEqual(guide.dial.map(\.code), [0xae,0xaa,0x7827])
        XCTAssertEqual(guide.dial.map(\.keys), [["Press dial"], ["Dial ↺"], ["Fn", "Dial ↻"]])
    }

    func testBothOfflineLayoutsMatchFirmwareDump() throws {
        guard let path = ProcessInfo.processInfo.environment["AKKO_REFERENCE"] else {
            throw XCTSkip("Set AKKO_REFERENCE to a verified local dump.")
        }
        let image = try Firmware(url: URL(fileURLWithPath: path))
        let factory = try XCTUnwrap(FactoryLayout(image: image))
        for mac in [true, false] {
            let guide = ShortcutGuide(mac: mac, keys: factory.keys, knob: factory.knob)
            let offline = ShortcutGuide(mac: mac)
            XCTAssertEqual(guide.connections, offline.connections)
            XCTAssertEqual(guide.keyboard, offline.keyboard)
            XCTAssertEqual(guide.lighting, offline.lighting)
            XCTAssertEqual(guide.audio, offline.audio)
            XCTAssertEqual(guide.dial, offline.dial)
            XCTAssertEqual(guide.functions, offline.functions)
            XCTAssertEqual(guide.macTopRow, offline.macTopRow)
            XCTAssertEqual(guide.system, offline.system)
            XCTAssertTrue(guide.other.isEmpty)
        }
    }
}
