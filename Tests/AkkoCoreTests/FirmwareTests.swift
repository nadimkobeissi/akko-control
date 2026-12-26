import XCTest
@testable import AkkoCore

private func sampleImage(revision: UInt8 = 2, count: Int = Firmware.capacity) -> Data {
    var data = Data(repeating: 0xFF,count:count)
    data.replaceSubrange(0..<8,with:[0,0x80,0,0x20,0x01,0x04,0,8] as [UInt8])
    data.replaceSubrange(555..<573,with:[0x12,1,0,2,0,0,0,64,0x2d,0x34,0xd7,0xe4,revision,0,1,2,0,1])
    return data
}

private class Bootloader {
    var usb = USB(boards:0,loaders:1,port:0,loaderPort:23,loaderIdentity:2)
    var memory = sampleImage()
    var listed = "Found DFU: [0x342D:0xDFA0] ver=0x1000\n"
    var protection = false
    var corruptWrite = false
    var failWrite = false
    var unstable = false
    var commands = [String]()

    func updater() -> Updater { Updater(run:run,scan:{ self.usb }) }
    func run(_ args: [String]) throws -> String {
        commands.append(args[0])
        switch args[0] {
        case "-l": return listed
        case "-U":
            XCTAssertEqual(Array(args.suffix(2)),["-Z","262144"])
            if protection { throw Issue("Read protection enabled") }
            try memory.write(to:URL(fileURLWithPath:args[1]))
            if unstable { memory[1100] ^= 1 }
            return "Upload successed!"
        case "-D":
            if failWrite { throw Issue("Transmission error") }
            let image = try Data(contentsOf:URL(fileURLWithPath:args[1]))
            memory.replaceSubrange(0..<image.count,with:image)
            if corruptWrite { memory[1000] ^= 0x01 }
            return "Download completed!"
        case "-R": return "Reset device completed!"
        default: throw Issue("Invalid command")
        }
    }
}

final class FirmwareTests: XCTestCase {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin")
    override func tearDown() {
        try? FileManager.default.removeItem(at:path)
        super.tearDown()
    }
    private func flash(_ b: Bootloader) throws {
        let image = try Firmware(data:sampleImage(revision:0x17,count:8193),name:"update.bin")
        try b.updater().install(image,port:23,backupURL:path,expectedRevision:2,progress:{ _ in })
    }
    func testHeadersAndLimits() throws {
        let data = sampleImage()
        let image = try Firmware(data:data,name:"stock.bin")
        XCTAssertEqual(image.digest.count,64)
        XCTAssertEqual(image.revision,2)
        for i in [3,4,7,565,566] {
            var damaged = data
            damaged[i] ^= 1
            XCTAssertThrowsError(try Firmware(data:damaged,name:"wrong.bin"))
        }
        XCTAssertThrowsError(try Firmware(data:Data(data.prefix(4096)),name:"short.bin"))
        XCTAssertThrowsError(try Firmware(data:data + Data([0]),name:"long.bin"))
    }
    func testStandaloneBackupComparesBothReadsAndKeepsOriginals() throws {
        let b = Bootloader()
        let saved = try b.updater().backup(port:23,to:path,expectedRevision:2)
        XCTAssertEqual(b.commands.filter{$0 != "-l"},["-U","-U"])
        XCTAssertEqual(saved.data,b.memory)
        XCTAssertEqual(saved.name,path.lastPathComponent)
        let attributes = try FileManager.default.attributesOfItem(atPath:path.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int,0o600)
        XCTAssertThrowsError(try b.updater().backup(port:23,to:path))
        XCTAssertEqual(try Data(contentsOf:path),b.memory)
    }
    func testFailedStandaloneBackupDoesNotPublishAFile() throws {
        let b = Bootloader()
        b.unstable = true
        XCTAssertThrowsError(try b.updater().backup(port:23,to:path))
        XCTAssertFalse(FileManager.default.fileExists(atPath:path.path))
        XCTAssertThrowsError(try b.updater().backup(port:23,to:path,expectedRevision:100))
        XCTAssertFalse(FileManager.default.fileExists(atPath:path.path))
    }

    func testHappyPath() throws {
        let b = Bootloader()
        let oldData = b.memory
        try flash(b)
        XCTAssertEqual(try Data(contentsOf:path),oldData)
        XCTAssertEqual(b.memory,sampleImage(revision:0x17))
        let commands = b.commands.filter { $0 != "-l" }
        XCTAssertEqual(commands.first,"-U")
        XCTAssertEqual(Array(commands.suffix(3)),["-D","-U","-R"])
        XCTAssertEqual(commands.filter{$0=="-D"}.count,1)
    }
    func testUSBIdentityAndCardinality() {
        let b = Bootloader()
        b.usb.loaderPort += 1
        XCTAssertThrowsError(try flash(b))
        b.usb.loaderPort = 23
        b.usb.loaders = 2
        XCTAssertThrowsError(try flash(b))
        b.usb.loaders = 1
        b.usb.boards = 1
        XCTAssertThrowsError(try flash(b))
        XCTAssertTrue(b.commands.isEmpty)
        b.usb.boards = 0
        b.listed += b.listed
        XCTAssertThrowsError(try flash(b))
        b.listed = "Found DFU: [0x342D:0xE4D7]\n"
        XCTAssertThrowsError(try flash(b))
        XCTAssertEqual(b.commands,["-l","-l"])
    }
    func testConfirmationCannotTransferToAnotherLoaderOnTheSamePort() throws {
        let b = Bootloader()
        let confirmed = b.usb
        let image = try Firmware(data: sampleImage(count: 8193), name: "update.bin")
        b.usb.loaderIdentity += 1
        XCTAssertThrowsError(try b.updater().install(image, port: 23, backupURL: path,
                                                     expectedRevision: 2, expectedLoader: confirmed) { _ in })
        XCTAssertTrue(b.commands.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))

        try b.updater().install(image, port: 23, backupURL: path, expectedRevision: 2, expectedLoader: b.usb) { _ in }
        XCTAssertEqual(b.commands.filter { $0 != "-l" }, ["-U", "-U", "-D", "-U", "-R"])
    }
    func testProtectionAndRevisionPreventWrite() {
        let b = Bootloader()
        b.protection = true
        XCTAssertThrowsError(try flash(b))
        b.protection = false
        b.memory = sampleImage(revision:3)
        XCTAssertThrowsError(try flash(b))
        XCTAssertFalse(b.commands.contains("-D"))
        XCTAssertFalse(b.commands.contains("-R"))
    }
    func testTruncatedBackupPreventsWrite() {
        let b = Bootloader()
        b.memory = sampleImage(count:8192)
        XCTAssertThrowsError(try flash(b))
        XCTAssertFalse(b.commands.contains("-D"))
    }
    func testBadReadbackKeepsDFUAndBackup() throws {
        let b = Bootloader()
        b.corruptWrite = true
        XCTAssertThrowsError(try flash(b))
        XCTAssertTrue(b.commands.contains("-D"))
        XCTAssertFalse(b.commands.contains("-R"))
        XCTAssertEqual(try Data(contentsOf:path),sampleImage())
    }
    func testInterruptedWriteNeverResets() {
        let b = Bootloader()
        b.failWrite = true
        XCTAssertThrowsError(try flash(b))
        XCTAssertFalse(b.commands.contains("-R"))
    }
    func testBackupMustBeRepeatable() throws {
        let b = Bootloader()
        b.unstable = true
        XCTAssertThrowsError(try flash(b))
        XCTAssertEqual(b.commands.filter{$0 == "-U"}.count,2)
        XCTAssertFalse(b.commands.contains("-D"))
    }
    func testRollbackUsesVerifiedOriginalInSameSession() throws {
        let b = Bootloader()
        b.corruptWrite = true
        let saved = b.memory
        do {
            try flash(b)
            XCTFail("Expected failure")
        } catch let ticket as Updater.Recovery {
            b.corruptWrite = false
            XCTAssertNotEqual(b.memory,saved)
            XCTAssertTrue(ticket.matches(b.usb))
            b.usb.loaderIdentity += 1
            XCTAssertFalse(ticket.matches(b.usb))
            XCTAssertThrowsError(try b.updater().restore(ticket) { _ in })
            XCTAssertEqual(b.commands.filter{$0 == "-D"}.count,1)
            b.usb.loaderIdentity -= 1
            try b.updater().restore(ticket) { _ in }
            XCTAssertEqual(b.memory,saved)
            XCTAssertEqual(b.commands.last,"-R")
        }
    }

    func testExperimentalBuildIfPresent() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent(".build/experimental/5075B-ANSI-UNVERIFIED.bin")
        try XCTSkipUnless(FileManager.default.fileExists(atPath:file.path))
        XCTAssertEqual(try Firmware(url:file).revision,0x17)
    }
}
