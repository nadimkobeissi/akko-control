import Foundation
import CryptoKit

public struct Firmware {
    public static let capacity = 256 * 1024
    public let data: Data
    public let name: String
    public var digest: String { SHA256.hash(data: data).map { String(format: "%02x",$0) }.joined() }
    public let revision: UInt16

    /// Identify the exact installer and full readback, regardless of filename.
    public var customFirmwareName: String? {
        switch digest {
        case "ab40a45401607538a51e90121f2e3870b101f1afb7761595b7e953c1023f35e2",
             "15fbe3f462b02fb54949e050eff08742a127805bfee46cbcdbfc409969c89ef9":
            return CustomFirmwareStatus.releaseName
        default: return nil
        }
    }

    func checkSource(_ old: Firmware) throws {
        let target = customFirmwareName
        let current = old.customFirmwareName
        if let target, current == nil && old.digest != FactoryLayout.knownDigest {
            throw Issue("\(target) targets a different controller image. The full backup was saved. No firmware was written.")
        }
        // A shorter image must never leave part of the custom code in flash.
        if (target != nil || current != nil) && old.data.dropFirst(data.count).contains(where: { $0 != 0 }) {
            throw Issue("This short installer would leave part of the current firmware in flash. Select the full 256 KiB backup from before the upgrade.")
        }
    }

    public init(url: URL) throws {
        guard url.pathExtension.lowercased() == "bin",
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.capacity else {
            throw Issue("Select a raw 5075B VIA .bin file of up to 256 KiB.")
        }
        try self.init(data: Data(contentsOf: url), name: url.lastPathComponent)
    }
    public init(data: Data, name: String) throws {
        guard (8192...Self.capacity).contains(data.count) else { throw Issue("Unexpected firmware size.") }
        let bytes = [UInt8](data)
        func word(_ i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[i+$1]) << ($1 * 8) } }
        let pc = word(4), sp = word(0)
        guard sp > 0x20000000, sp <= 0x20010000, sp % 4 == 0, pc & 1 == 1,
              (0x08000009..<(0x08000000 + data.count)).contains(pc) else {
            throw Issue("The file has an invalid WB32 application header.")
        }
        let prefix: [UInt8] = [0x12,1,0,2,0,0,0,64,0x2d,0x34,0xd7,0xe4]
        guard let pos = data.range(of: Data(prefix))?.upperBound, pos+6 <= data.endIndex else {
            throw Issue("No USB descriptor for 342D:E4D7. Choose firmware for the ANSI 5075B VIA.")
        }
        revision = UInt16(data[pos]) | UInt16(data[pos+1]) << 8
        self.name = name
        self.data = data
    }
}

public struct Updater {
    public static var helper: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/wb32") }
    public static var available: Bool { FileManager.default.isExecutableFile(atPath: helper.path) }
    var run: ([String]) throws -> String
    var scan: () -> USB
    public init() { self.init(run: Self.invoke, scan: USB.scan) }
    init(run: @escaping ([String]) throws -> String, scan: @escaping () -> USB) {
        self.run = run; self.scan = scan
    }

    private static func invoke(_ arguments: [String]) throws -> String {
        guard available else { throw Issue("Open the packaged Akko Control app to use its WB32 updater.") }
        let p = Process(), log = Pipe()
        p.executableURL = helper
        p.arguments = arguments
        p.standardOutput = log
        p.standardError = log
        p.standardInput = FileHandle.nullDevice
        p.environment = ["LANG": "C"]
        try p.run()
        let text = String(decoding: log.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Issue("WB32 updater stopped.\n" + String(text.suffix(600))) }
        return text
    }
    // Tie every step to the same IOKit instance, even if another device takes its USB port.
    private func check(_ expected: USB) throws {
        try expected.checkLoader(on:expected.loaderPort)
        let changed = Issue("The bootloader connection changed. Update stopped.")
        guard scan() == expected else { throw changed }
        let devices = try run(["-l"]).split(separator: "\n").filter { $0.contains("Found DFU:") }
        guard devices.count == 1 && devices[0].uppercased().contains("0X342D:0XDFA0") else {
            throw Issue("The updater could not identify a single WB32 bootloader.")
        }
        guard scan() == expected else { throw changed }
    }

    private func read(_ device: USB, to url: URL) throws -> Firmware {
        try check(device)
        guard !FileManager.default.fileExists(atPath: url.path) else { throw Issue("Choose a new backup name.") }
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(at:url) } }
        let log = try run(["-U",url.path,"-Z",String(Firmware.capacity)])
        guard log.contains("Upload successed!"), scan() == device else { throw Issue("Firmware could not be read reliably.") }
        let image = try Firmware(url: url)
        guard image.data.count == Firmware.capacity else { throw Issue("Backup size mismatch.") }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        keep = true
        return image
    }

    private func verifiedBackup(_ device: USB, to url: URL, revision: UInt32?,
                                progress: (String) -> Void) throws -> Firmware {
        guard !FileManager.default.fileExists(atPath:url.path) else { throw Issue("Choose a new backup name.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:folder) }
        let first = try read(device,to:folder.appendingPathComponent("first.bin"))
        if let revision, revision != first.revision {
            throw Issue("The backup’s USB revision differs from the original keyboard. Operation stopped.")
        }
        progress("Checking the backup against the controller…")
        guard try read(device,to:folder.appendingPathComponent("second.bin")).data == first.data else {
            throw Issue("The two firmware reads differed. Check the connection before retrying.")
        }
        try first.data.write(to:url,options:.withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        let saved = try Firmware(url:url)
        guard saved.data == first.data else { throw Issue("The file on disk differs from the backup. Operation stopped.") }
        return saved
    }

    public func backup(port: UInt32, to url: URL, expectedRevision: UInt32? = nil) throws -> Firmware {
        let device = scan()
        try device.checkLoader(on:port)
        return try verifiedBackup(device,to:url,revision:expectedRevision) { _ in }
    }

    public func restart(port: UInt32) throws {
        let device = scan()
        try device.checkLoader(on:port)
        try reset(device)
    }

    private func reset(_ device: USB) throws {
        try check(device)
        guard try run(["-R"]).contains("Reset device completed!") else { throw Issue("Reconnect the keyboard to restart.") }
    }

    /// Available only after a failed write, for this IOKit instance and the verified original bytes.
    public struct Recovery: LocalizedError {
        fileprivate let device: USB
        fileprivate let original: Firmware
        fileprivate let reason: String
        public var name: String { original.name }
        public var errorDescription: String? {
            "The write could not be verified. Leave the cable connected and stay in DFU. Use Restore backup on the Firmware page.\n\n" + reason
        }
        public func matches(_ usb: USB) -> Bool { usb == device }
    }

    public func restore(_ ticket: Recovery, progress: (String) -> Void) throws {
        try write(ticket.original, device:ticket.device, original:ticket.original, progress:progress)
    }

    public func install(_ image: Firmware, port: UInt32, backupURL: URL, expectedRevision: UInt32,
                        expectedLoader: USB? = nil, progress: (String) -> Void) throws {
        let device = expectedLoader ?? scan()
        try device.checkLoader(on: port)
        progress("Backing up the current firmware…")
        let old = try verifiedBackup(device,to:backupURL,revision:expectedRevision,progress:progress)
        try image.checkSource(old)
        try write(image,device:device,original:old,progress:progress)
    }

    private func write(_ image: Firmware, device: USB, original: Firmware, progress: (String) -> Void) throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                            reason: "Updating keyboard firmware")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("image.bin")
        try image.data.write(to: input, options: .atomic)
        try check(device)
        progress("Writing firmware and verifying each page…")
        do {
            let log = try run(["-D",input.path])
            guard log.contains("Download completed!") else { throw Issue("Write did not finish.") }
            progress("Checking the installed bytes…")
            let readback = try read(device,to:folder.appendingPathComponent("verify.bin"))
            var expected = original.data
            expected.replaceSubrange(0..<image.data.count,with:image.data)
            guard readback.data == expected else { throw Issue("Readback did not match the expected flash contents.") }
        } catch {
            throw Recovery(device:device,original:original,reason:error.localizedDescription)
        }
        do { try reset(device) }
        catch { throw Issue("The firmware was verified. Automatic restart failed. Reconnect the keyboard to restart.") }
    }
}
