import XCTest
@testable import AkkoCore

private final class FakeHID {
    var map = [UInt8](repeating: 0, count: 900)
    var dial = [UInt8](repeating: 0, count: 20)
    var lighting: [UInt8: [UInt8]] = [2: [90,2,70,130,255], 3: [88,3,121,111,200]]
    var colors = [UInt8](repeating: 0, count: 720)
    var macros = [UInt8](repeating: 0, count: 2398)
    var sleep: UInt8 = 7
    var debounce: UInt8?
    var cookie: [UInt8] = [65,75,68,1]
    var activeSlot: UInt8?
    var writes = [[UInt8]]()
    var ignoreSleep = false
    var layerCount: UInt8 = 5
    var rollover: UInt8? = 1
    var matrix = [UInt8](repeating:0,count:12)
    var modeReads = 0
    var ignoreMain = false
    var status: [UInt8]?
    var storageOK = true
    var ignoredWrites = [[UInt8]]()
    var rolloverDelay = 0
    var ignoreSlot = false

    func via(_ writable: Bool = false) -> VIA {
        VIA(revision: 2, writable: writable, exchange: exchange)
    }
    func exchange(_ q: [UInt8]) throws -> [UInt8] {
        XCTAssertEqual(q.count,32)
        var r = q
        let channel = q[1], field = q[2]
        let offset = Int(q[1])*256 + Int(q[2]), count = Int(q[3])
        let dialOffset = Int(q[1])*4 + Int(q[3])*2
        if [5,7,9,11,15,21].contains(q[0]) || (q[0] == 0x21 && channel == 1) { writes.append(q) }
        if let header = ignoredWrites.first, q.starts(with:header) {
            ignoredWrites.removeFirst()
            return q
        }
        switch q[0] {
        case 1: r[2] = 12
        case 2:
            XCTAssertEqual(field,0)
            if channel == 3 { r[3..<15] = matrix[0..<12] }
            else { XCTAssertEqual(channel,4) }
        case 11: r[1] = 1
        case 0x21:
            if channel == 0 {
                modeReads += 1
                if let rollover { r[2] = rollover } else { r[0] = 255 }
                if rolloverDelay > 0 { r[2] ^= 1; rolloverDelay -= 1 }
            } else {
                XCTAssertEqual(channel,1)
                XCTAssertLessThanOrEqual(field,1)
                rollover = field
            }
        case 17: r[1] = layerCount
        case 18: r[4..<(4+count)] = map[offset..<(offset+count)]
        case 4, 5:
            let i = (Int(q[1])*90 + Int(q[2])*15 + Int(q[3]))*2
            if q[0] == 4 { r[4...5] = map[i...(i+1)] }
            else { map[i...(i+1)] = q[4...5] }
        case 20: r[4...5] = dial[dialOffset...(dialOffset+1)]
        case 21: dial[dialOffset...(dialOffset+1)] = q[4...5]
        case 8, 7:
            let get = q[0] == 8
            if channel != 0 {
                let idx = Int(field)-1
                let size = field == 4 ? 2 : 1
                if get { r[3..<(3+size)] = lighting[channel]![idx..<(idx+size)] }
                else if !(ignoreMain && channel == 3) {
                    let mode = lighting[channel]![1]
                    if (field == 1 || field == 4) && mode == 0 { break }
                    if channel == 2 && (2...5).contains(mode) && field == 1 { break }
                    if channel == 2 && (6...14).contains(mode) && field == 4 { break }
                    if field == 1, status != nil {
                        let limit = channel == 3 ? 104 : 150
                        let level = Int(q[3]) * limit / 255
                        lighting[channel]![0] = UInt8((level * 255 + limit - 1) / limit)
                    } else {
                        lighting[channel]![idx..<(idx+size)] = q[3..<(3+size)]
                    }
                }
                break
            }
            switch field {
            case 1:
                if get { r[3] = sleep }
                else if !ignoreSleep {
                    sleep = q[3]
                    if status != nil && storageOK { r[4] = 0xAC }
                }
            case 2:
                if get { r[3] = 4 }
                else if !ignoreSlot { activeSlot = q[3] }
            case 3:
                let i = (Int(q[3])*90 + Int(q[4])*15 + Int(q[5]))*2
                if get { r[6...7] = colors[i...(i+1)] }
                else { colors[i...(i+1)] = q[6...7] }
            case 4:
                XCTAssertTrue(get)
                let i = Int(q[3])*256 + Int(q[4])
                let size = Int(q[5])
                XCTAssertLessThanOrEqual(size,26)
                r[6..<(6+size)] = colors[i..<(i+size)]
            case 0xA7:
                if let ms = debounce {
                    if get { r[3...6] = cookie[0...3]; r[7] = ms }
                    else { XCTAssertEqual(Array(q[3...6]),cookie); debounce = q[7] }
                } else { r[0] = 255 }
            case 0xA8:
                XCTAssertTrue(get)
                if let status {
                    r[3...10] = status[0...7]
                    if let activeSlot { r[9] = activeSlot }
                } else { r[0] = 255 }
            default: throw Issue("Unknown field")
            }
        case 9:
            XCTAssertTrue([2,3].contains(channel))
            if status != nil && storageOK { r[2] = 0xAC }
        case 12: r[1] = 16
        case 13: r[1] = UInt8(macros.count >> 8); r[2] = UInt8(macros.count & 255)
        case 14: r[4..<(4+count)] = macros[offset..<(offset+count)]
        case 15: macros[offset..<(offset+count)] = q[4..<(4+count)]
        default: throw Issue("Unexpected command")
        }
        return r
    }
}

final class VIATests: XCTestCase {
    func testReadOnlySession() throws {
        let board = FakeHID()
        board.map[899] = 13
        board.colors[719] = 0xDC
        let via = board.via()
        let p = try via.read()
        XCTAssertEqual(p.keys.last, 13)
        XCTAssertEqual(p.colors.last,0xDC00)
        XCTAssertEqual(p.layers,5)
        XCTAssertEqual(p.firmware,0)
        XCTAssertNil(p.debounce)
        XCTAssertEqual(p.macroBytesUsed,16)
        var n = p
        n.sleep = 0
        XCTAssertThrowsError(try via.apply(old:p,new:n) { _ in XCTFail() })
        XCTAssertTrue(board.writes.isEmpty)
    }

    func testReadbackAndBackupOrder() throws {
        let board = FakeHID(), via = board.via(true)
        let old = try via.read()
        var new = old
        new.keys[449] = 0x5221
        new.knob?[9] = 0x00A8
        new.sleep = 3
        new.colors[359] = 0x28EF
        new.main = Light(brightness: 250,effect: 2,speed: 61,hue: 12,saturation: 11)
        new.side?.effect = 0
        try new.setMacro(14,bytes:Macro.encode("hello{tap 28}"))
        var backedUp = false
        new.main.effect = 45
        let result = try via.apply(old:old,new:new,showSlot:3) { snapshot in
            XCTAssertTrue(board.writes.isEmpty)
            XCTAssertEqual(snapshot,old)
            backedUp = true
        }
        XCTAssertTrue(backedUp)
        XCTAssertEqual(result,new)
        XCTAssertEqual(board.activeSlot,3)
        XCTAssertEqual(board.writes.filter{$0[0] == 5}.count,1)
        XCTAssertEqual(board.writes.filter{$0[0] == 9}.count,2)
        let macros = board.writes.filter{$0[0] == 15}
        XCTAssertEqual(Array(macros.first!.prefix(5)),[15,9,93,1,255])
        XCTAssertEqual(Array(macros.last!.prefix(5)),[15,9,93,1,0])
        XCTAssertFalse(board.writes.contains { $0[0] == 7 && $0[2] == 0xA7 })
    }

    func testGuardBeforeWrites() throws {
        let board = FakeHID(), via = board.via(true)
        let old = try via.read()
        var new = old
        new.debounce = 4
        XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in XCTFail() })
        new = old
        new.sleep = 4
        XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in throw Issue("Disk full") })
        XCTAssertThrowsError(try via.apply(old:old,new:new,showSlot:4) { _ in XCTFail() })
        board.sleep = 0
        XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in XCTFail() })
        XCTAssertTrue(board.writes.isEmpty)
        board.layerCount = 4
        XCTAssertThrowsError(try via.read())
    }

    func testDebounceNeedsVersionedSignature() throws {
        let board = FakeHID(), via = board.via(true)
        board.debounce = 5
        board.cookie[3] = 2
        XCTAssertNil(try via.read().debounce)
        board.cookie[3] = 1
        let old = try via.read()
        XCTAssertEqual(old.debounce,5)
        var new = old
        new.debounce = 21
        XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in XCTFail() })
        new.debounce = 1
        XCTAssertEqual(try via.apply(old:old,new:new) { _ in }.debounce,1)
        XCTAssertEqual(board.writes.count,1)
        XCTAssertEqual(Array(board.writes[0].prefix(8)),[7,0,0xA7,65,75,68,1,1])
    }

    func testLostWriteAndWrongResponsesFail() throws {
        let board = FakeHID(), via = board.via(true)
        let old = try via.read()
        var new = old
        new.sleep = 6
        board.ignoreSleep = true
        XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in })
        for reply in [[UInt8](repeating:0,count:32), [1,0,12]] {
            let bad = VIA(revision:2,writable:false) { _ in reply }
            XCTAssertThrowsError(try bad.read())
        }
    }

    func testProfileValidationAndRecovery() throws {
        let original = try FakeHID().via().read()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        try original.save(to:url)
        let restored = try JSONDecoder().decode(Profile.self,from:Data(contentsOf:url))
        XCTAssertEqual(restored,original)
        try restored.validate(against:original)
        var n = restored
        n.revision += 1
        XCTAssertThrowsError(try n.validate(against:original))
        n = restored
        n.keys.removeLast()
        XCTAssertThrowsError(try n.validate(against:original))
        n = restored
        n.sleep = 9
        XCTAssertThrowsError(try n.validate(against:original))
        n = restored
        n.macroData = Array(repeating:1,count:n.macroData.count)
        XCTAssertThrowsError(try n.validate(against:original))
        XCTAssertThrowsError(try n.macros())
    }

    func testMacroCodecAndLimits() throws {
        let t = "a{{b}\n{down E3}c{up E3}{wait 100}{tap 28}"
        let encoded = try Macro.encode(t)
        XCTAssertEqual(Macro.describe(encoded),t)
        XCTAssertEqual(try Macro.encode("{wait 17}"),[1,4,49,55,124])
        for bad in ["☃","{down 00}","{wait 10000}","{wait -1}","{byte 01}","{bad FF}","{tap"] {
            XCTAssertThrowsError(try Macro.encode(bad))
        }
        var p = try FakeHID().via().read()
        XCTAssertThrowsError(try p.setMacro(16,bytes:[50]))
        XCTAssertThrowsError(try p.setMacro(15,bytes:Array(repeating:65,count:2383)))
        try p.setMacro(15,bytes:Array(repeating:65,count:2382))
        XCTAssertEqual(p.macroBytesUsed,2398)
    }
}

extension VIATests {
    private var customStatus: [UInt8] { [65,75,82,3,5,8,2,0] }

    func testLiveCustomFirmwareIdentityAndProfileImport() throws {
        let b = FakeHID(), via = b.via(true)
        let legacy = try via.read()
        b.status = customStatus
        b.status?[3] = 4
        XCTAssertNil(try via.read().customFirmware)
        b.status = customStatus
        b.status?[6] = 4
        XCTAssertThrowsError(try via.read())
        b.status = customStatus
        let live = try via.read()
        XCTAssertEqual(live.customFirmware?.name,"Custom Firmware 1.0")
        XCTAssertEqual(live.customFirmware?.protocolVersion, 3)
        XCTAssertEqual(live.customFirmware?.pressMS,5)
        XCTAssertEqual(live.customFirmware?.releaseMS,8)
        XCTAssertNil(live.debounce)
        XCTAssertEqual(try legacy.forImport(on:live),live)
        XCTAssertEqual(try live.forImport(on:legacy),legacy)
        XCTAssertEqual(try legacy.differencesAfterDFU(on:live),[])
        var stale = live
        stale.customFirmware?.slot = 1
        XCTAssertThrowsError(try via.apply(old:live,new:stale) { _ in XCTFail() })
        var changed = live
        changed.sleep = 1
        b.activeSlot = 1
        XCTAssertThrowsError(try via.apply(old:live,new:changed) { _ in XCTFail() })
        XCTAssertTrue(b.writes.isEmpty)
    }

    func testCustomFirmwarePreservesFormatOneBackups() throws {
        let board = FakeHID()
        board.status = customStatus
        let live = try board.via().read()
        let data = try JSONEncoder().encode(live)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let status = try XCTUnwrap(json["reliability"] as? [String: Any])
        XCTAssertEqual(status["version"] as? Int, 3)
        XCTAssertEqual(status["slot"] as? Int, 2)
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: data), live)
    }

    func testBatterySaverIsStagedAndVerified() throws {
        let b = FakeHID(), via = b.via(true)
        b.status = customStatus
        let old = try via.read()
        var new = old
        new.stageBatterySaver()
        XCTAssertTrue(b.writes.isEmpty)
        XCTAssertEqual(new.differences(from:old),["Backlight","Sidelights","Sleep"])
        let saved = try via.apply(old:old,new:new) { XCTAssertEqual($0,old) }
        XCTAssertEqual(saved,new)
        XCTAssertEqual(saved.sleep,1)
        XCTAssertEqual(saved.main.effect,0)
        XCTAssertEqual(saved.side?.effect,0)
        XCTAssertEqual(try old.differencesAfterDFU(on:saved),["Backlight","Sidelights","Sleep"])
    }

    func testRetriesOnlyUnchangedAssignments() throws {
        let b = FakeHID(), via = b.via(true)
        b.status = customStatus
        let old = try via.read()
        var new = old
        new.keys[0] = 0x11
        new.knob?[1] = 0x44
        new.colors[3] = 0x1101
        new.main.brightness = 208
        new.side?.brightness = 159
        new.sleep = 3
        let headers: [[UInt8]] = [[5],[21],[7,0,1],[7,0,3],[7,3,1],[7,2,1]]
        b.ignoredWrites = headers
        let saved = try via.apply(old:old,new:new) { _ in }
        for header in headers {
            XCTAssertEqual(b.writes.filter { $0.starts(with:header) }.count,2)
        }
        XCTAssertEqual(saved.main.brightness,206)
        XCTAssertEqual(saved.side?.brightness,159)
        XCTAssertTrue(b.ignoredWrites.isEmpty)
        XCTAssertEqual(b.writes.filter { $0[0] == 9 }.count,2)
        XCTAssertEqual(saved,try via.read())
    }

    func testConflictingValueAndTimeoutNeverReplay() throws {
        for timeout in [false,true] {
            let b = FakeHID()
            let via = VIA(revision:2,writable:true) { packet in
                let response = try b.exchange(packet)
                if packet[0] == 5 {
                    if timeout { throw Issue("Timed out.") }
                    b.map[1] = 22
                }
                return response
            }
            let old = try via.read()
            var new = old
            new.keys[0] = 17
            new.sleep = 4
            XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in })
            XCTAssertEqual(b.writes.count,1)
            XCTAssertEqual(b.sleep,old.sleep)
        }
    }

    func testIgnoredMacroGuardAndPayloadStaySafe() throws {
        for header: [UInt8] in [[15,9,93,1,255],[15,0,0]] {
            let b = FakeHID(), via = b.via(true)
            let old = try via.read()
            var new = old
            try new.setMacro(0,bytes:Macro.encode("hello"))
            b.ignoredWrites = [header,header]
            XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in })
            XCTAssertEqual(b.macros.last,header[1] == 9 ? 0 : 255)
            XCTAssertEqual(b.macros[0],0)
            XCTAssertFalse(b.writes.contains { $0.starts(with:[15,9,93,1,0]) })
        }
    }

    func testFailedStorageReceiptAndUnverifiedLighting() throws {
        for kind in 0..<3 {
            let b = FakeHID(), via = b.via(true)
            b.status = customStatus
            let old = try via.read()
            var new = old
            if kind == 0 { new.sleep = 3 }
            else { new.main.hue = 99 }
            b.storageOK = false
            b.ignoreMain = kind == 2
            XCTAssertThrowsError(try via.apply(old:old,new:new) { _ in })
            XCTAssertEqual(b.writes.filter { $0[0] == 9 }.count,kind == 1 ? 1 : 0)
        }
    }

    func testSlotVerificationRecordingAndReload() throws {
        let b = FakeHID(), via = b.via(true)
        b.status = customStatus
        b.status?[7] = 1
        let recording = try via.read()
        XCTAssertThrowsError(try via.apply(old:recording,new:recording,showSlot:1) { _ in XCTFail() })
        XCTAssertTrue(b.writes.isEmpty)
        b.status = customStatus
        let old = try via.read()
        b.ignoreSlot = true
        XCTAssertThrowsError(try via.apply(old:old,new:old,showSlot:1) { _ in })
        XCTAssertFalse(b.writes.contains { $0[0] == 9 })
        b.ignoreSlot = false
        let refreshed = try via.read()
        let shown = try via.apply(old:refreshed,new:refreshed,showSlot:1) { _ in }
        XCTAssertEqual(shown.customFirmware?.slot,1)
        XCTAssertEqual(shown.slotToRestore(on:old),1)
        XCTAssertEqual(try shown.differencesAfterDFU(on:refreshed),["Color slot 2"])
        XCTAssertEqual(b.writes.filter { $0[0] == 9 }.count,1)
    }

    func testRolloverWaitsWithoutResendingTheWrite() throws {
        let b = FakeHID(), via = b.via(true)
        let old = try via.read()
        var new = old
        new.nkro = false
        let result = try via.apply(old:old,new:new) { _ in b.rolloverDelay = 2 }
        XCTAssertEqual(result,new)
        XCTAssertEqual(b.writes.count,1)
    }
}

extension VIATests {
    func testMatrixRowOrderEdgesAndFailures() throws {
        let board = FakeHID()
        board.matrix = [0x40,1, 0,0x80, 0,0x10, 0x20,0, 0,0, 0x40,0]
        XCTAssertEqual(try board.via().switches().pressed, [0,14,22,34,58,89])
        board.matrix[0] = 128
        XCTAssertThrowsError(try board.via().switches())
        XCTAssertThrowsError(try MatrixSample([2,3,0]))
        XCTAssertTrue(board.writes.isEmpty)
    }

    func testModeReadWriteAndLegacyProfiles() throws {
        let b = FakeHID()
        let old = try b.via().read()
        XCTAssertTrue(old.stockLayout)
        XCTAssertEqual(old.nkro,true)
        XCTAssertEqual(old.sleepLabels[7],"2 minutes (default)")
        var new = old
        new.nkro = false
        XCTAssertThrowsError(try b.via().apply(old:old,new:new) { _ in XCTFail() })
        XCTAssertTrue(b.writes.isEmpty)
        let updated = try b.via(true).apply(old:old,new:new) { XCTAssertEqual($0, old) }
        XCTAssertEqual(updated.nkro,false)
        XCTAssertEqual(b.writes.map{Array($0.prefix(3))},[[0x21,1,0]])
        var legacy = old
        legacy.nkro = nil
        let restored = try JSONDecoder().decode(Profile.self,from:JSONEncoder().encode(legacy))
        XCTAssertEqual(try restored.forImport(on:updated).nkro,false)
    }

    func testUnsupportedRolloverIsNotWritten() throws {
        let b = FakeHID()
        b.rollover = nil
        let old = try b.via().read()
        XCTAssertNil(old.nkro)
        var new = old
        new.nkro = true
        XCTAssertThrowsError(try b.via(true).apply(old:old,new:new) { _ in XCTFail() })
        b.rollover = 7
        XCTAssertNil(try b.via().read().nkro)
        b.debounce = 5
        b.modeReads = 0
        XCTAssertNil(try b.via().read().nkro)
        XCTAssertEqual(b.modeReads,0)
        XCTAssertTrue(b.writes.isEmpty)
    }

    func testOffAndRestrictedEffectsAcceptColors() throws {
        let b = FakeHID()
        b.lighting[3]![1] = 0
        b.lighting[2]![1] = 9
        let via = b.via(true)
        let old = try via.read()
        var new = old
        new.main.brightness = 90
        new.main.hue = 199
        new.side?.hue = 88
        XCTAssertEqual(try via.apply(old:old,new:new) { _ in },new)
        XCTAssertEqual(b.writes.filter{$0[0] == 7 && $0[2] == 2}.map{$0[3]},[1,0,1,9])
    }

    func testPaletteSwitchEnablesOffMatrixAndChecksReadback() throws {
        for drop in [false,true] {
            let b = FakeHID()
            b.ignoreMain = drop
            b.lighting[3]![1] = 0
            let via = b.via(true), old = try via.read()
            if drop {
                XCTAssertThrowsError(try via.apply(old:old,new:old,showSlot:2) { _ in })
            } else {
                let read = try via.apply(old:old,new:old,showSlot:2) { _ in }
                XCTAssertEqual(read.main.effect,45)
                XCTAssertEqual(b.activeSlot,2)
                XCTAssertEqual(Array(b.writes.first!.prefix(4)),[7,3,2,45])
            }
        }
    }

    func testSidelightModesAndTiming() throws {
        XCTAssertEqual(SideEffects.names.count,43)
        XCTAssertEqual(SideEffects.names[36],"Alternating")
        XCTAssertEqual(SideEffects.interval(36),500)
        XCTAssertEqual(SideEffects.names[42],"Twinkle 6")
        XCTAssertEqual(SideEffects.interval(42),5)
        XCTAssertNil(SideEffects.interval(25))
        let old = try FakeHID().via().read()
        var changed = old
        changed.side?.effect = 42
        try changed.validate(against:old)
        changed.side?.effect = 43
        XCTAssertThrowsError(try changed.validate(against:old))
    }

    func testKnownBackupFactoryTablesAndDFUCommand() throws {
        guard let path = ProcessInfo.processInfo.environment["AKKO_REFERENCE"] else { throw XCTSkip("Set AKKO_REFERENCE to a verified local dump.") }
        let image = try Firmware(url:URL(fileURLWithPath:path))
        let factory = try XCTUnwrap(FactoryLayout(image:image))
        var other = image.data
        other[0x120A6] ^= 1
        XCTAssertNil(FactoryLayout(image:try Firmware(data:other,name:"other.bin")))
        let b = FakeHID()
        let old = try b.via().read()
        let restored = try factory.restoring(old,layers:[0,4],includeKeys:true,includeDial:true,includeColors:true)
        XCTAssertEqual(restored.keys[0],0x29)
        XCTAssertEqual(restored.keys[360],0x7C00)
        XCTAssertEqual(restored.keys[180],0)
        XCTAssertEqual(restored.knob?[0],0xAA)
        XCTAssertEqual(restored.knob?[1],0xA9)
        XCTAssertEqual(restored.knob?[2],0)
        XCTAssertEqual(restored.colors.first,0x55FF)
        XCTAssertEqual(restored.macroData,old.macroData)
        XCTAssertThrowsError(try b.via().enterBootloader(matching:old,reference:factory))
        b.sleep = 5
        XCTAssertThrowsError(try b.via(true).enterBootloader(matching:old,reference:factory))
        XCTAssertTrue(b.writes.isEmpty)
        b.sleep = 7
        try b.via(true).enterBootloader(matching:old,reference:factory)
        XCTAssertEqual(b.writes.map{$0[0]},[0x0B])
    }
}
