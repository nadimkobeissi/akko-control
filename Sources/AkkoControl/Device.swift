import AkkoCore
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable {
    case keymap = "Keymap", lights = "Lighting", macros = "Macros", behavior = "Performance", tester = "Key tester"
    case shortcuts = "Cheat sheet", backups = "Backups", firmware = "Firmware"
    var icon: String {
        switch self {
        case .keymap: return "keyboard"
        case .lights: return "lightbulb.max"
        case .macros: return "command"
        case .behavior: return "slider.horizontal.3"
        case .tester: return "rectangle.and.hand.point.up.left"
        case .shortcuts: return "book"
        case .backups: return "clock.arrow.circlepath"
        case .firmware: return "cpu"
        }
    }
    var subtitle: String {
        switch self {
        case .keymap: return "Choose a key or the dial to change its assignment."
        case .lights: return "Set the backlight, side strips and individual key colors."
        case .macros: return "Store keystrokes on the keyboard and assign them in Keymap."
        case .behavior: return "Adjust how the keyboard handles keypresses and idle time."
        case .tester: return "Check physical switches directly on the USB keyboard."
        case .shortcuts: return "Slide the underside switch right for Mac, left or center for Windows."
        case .backups: return "Save your setup or review settings from an earlier backup."
        case .firmware: return "Back up the controller and install a local firmware image."
        }
    }
}

enum Prompt: String, Identifiable {
    case reload, apply, flash, restore, restart, enterDFU
    var id: String { rawValue }
}

@MainActor final class Device: ObservableObject {
    @Published var page = Page.keymap
    @Published var usb = USB.scan()
    @Published var current: Profile?
    @Published var draft: Profile?
    @Published var busy: String?
    @Published var error: String?
    @Published var notice: String?
    @Published var prompt: Prompt?
    @Published var stale = false
    @Published var showSlot: Int?
    @Published var recovery: Updater.Recovery?
    @Published var testing = false
    @Published var factory: FactoryLayout?
    @Published var firmware: Firmware?
    @Published var flashPort: UInt32?
    @Published var flashRevision: UInt32?
    @Published var flashStatus = ""
    @Published private(set) var beforeDFU: Profile?
    private var awaitingReturn: (port: UInt32, settings: Profile)?
    @Published var saved: [URL] = []
    @Published var macroIndex = 0
    @Published var macroText = ""
    @Published var layer = 2
    @Published var key = 0
    @Published var assigningMacro: Int?
    private var loadedID: UInt64?
    private var clearing: Task<Void,Never>?
    private var job: Task<Void,Never>?

    var changes: [String] {
        guard let current, let draft else { return [] }
        var changes = draft.differences(from: current)
        if let n = showSlot {
            let enable = draft.stockLayout && draft.main.effect == 0
            changes.append((enable ? "Enable backlight and show slot " : "Show slot ") + String(n + 1))
        }
        return changes
    }
    var dirty: Bool { !changes.isEmpty || macroEditing }
    var available: Bool { usb.connected && loadedID == usb.identity && !stale }
    var macroEditing: Bool {
        guard let a = try? draft?.macros(), a.indices.contains(macroIndex) else { return false }
        return Macro.describe(a[macroIndex]) != macroText
    }
    var hasReference: Bool { factory != nil && current?.stockLayout == true }
    var canEnterDFU: Bool {
        available && !dirty && hasReference && current?.nkro != nil && usb.loaders == 0 &&
        flashPort == usb.port && flashRevision == usb.revision && Updater.available
    }
    var canFlash: Bool {
        guard recovery == nil, let port = flashPort, flashRevision != nil, firmware != nil, !dirty, Updater.available else { return false }
        return (try? usb.checkLoader(on: port)) != nil
    }
    var canRestore: Bool { recovery?.matches(usb) == true && Updater.available }
    var connection: String {
        if usb.loaders > 0 { return "DFU detected" }
        if usb.boards > 1 { return "Multiple keyboards" }
        return usb.connected ? (available ? "USB connected" : "USB detected") : "Disconnected"
    }
    nonisolated static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Akko Control/Backups")
    }
    nonisolated static func backupURL(_ reason: String, ext: String = "json") throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        return directory.appendingPathComponent("\(fmt.string(from: Date())) \(reason).\(ext)")
    }
    nonisolated static func reference(in urls: [URL]) -> FactoryLayout? {
        for url in urls where url.pathExtension.lowercased() == "bin" {
            if let image = try? Firmware(url:url), let table = FactoryLayout(image:image) { return table }
        }
        return nil
    }
    func list() {
        saved = ((try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["json","bin"].contains($0.pathExtension) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        if factory == nil { factory = Self.reference(in:saved) }
    }
    func say(_ text: String) {
        notice = text
        clearing?.cancel()
        clearing = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { notice = nil }
        }
    }
    func poll() {
        guard busy == nil else { return }
        let now = USB.scan()
        if now == usb { return }
        if prompt == .flash || prompt == .restore { prompt = nil }
        usb = now
        if let recovery, !recovery.matches(now) {
            self.recovery = nil
            flashPort = nil; flashRevision = nil
            flashStatus = "The original bootloader session ended. Keep the saved .bin backup and contact Akko if the keyboard cannot start."
        }
        if usb.loaders > 0 {
            page = .firmware
            if let port = flashPort, let current, (try? usb.checkLoader(on:port)) != nil {
                awaitingReturn = (port,current)
            }
        }
        if usb.connected && loadedID != usb.identity {
            beforeDFU = nil
            if awaitingReturn?.port != usb.port { awaitingReturn = nil }
            flashPort = nil; flashRevision = nil
            if !dirty { reload() }
            else { stale = true }
        }
    }
    func start() {
        list()
        if usb.loaders > 0 { page = .firmware }
        if usb.connected { reload() }
    }
    func requestReload() {
        if dirty { prompt = .reload } else { reload() }
    }
    func work<T>(_ message: String, _ operation: @escaping () throws -> T, done: @escaping (T) -> Void) {
        guard busy == nil, !testing else { return }
        busy = message; notice = nil
        job = Task {
            do {
                let value = try await Task.detached(priority: .userInitiated, operation: operation).value
                done(value)
            } catch {
                if let ticket = error as? Updater.Recovery {
                    self.recovery = ticket
                    self.page = .firmware
                }
                self.error = error.localizedDescription
            }
            busy = nil
            list()
            poll()
        }
    }
    func reload() {
        let expected = USB.scan()
        usb = expected
        guard expected.connected else { return }
        work("Reading keyboard…", { try VIA.connected(expected) { try $0.read() } }) { p in
            if self.current != p {
                self.flashPort = nil; self.flashRevision = nil
            }
            self.loadedID = expected.identity
            self.current = p; self.stale = false; self.revert()
            if let prior = self.awaitingReturn, prior.port == expected.port {
                self.awaitingReturn = nil
                do {
                    let changes = try prior.settings.differencesAfterDFU(on:p)
                    if changes.isEmpty {
                        self.flashStatus = "Reconnected. All readable settings match the pre-DFU backup."
                    } else {
                        self.beforeDFU = prior.settings
                        self.flashStatus = "Changed after DFU · " + changes.joined(separator:", ")
                    }
                } catch {
                    self.flashStatus = "Reconnected. The saved profile doesn’t match this firmware layout."
                }
            }
        }
    }
    func reviewBeforeDFU() {
        guard let beforeDFU, let current, available, !dirty else { return }
        do {
            draft = try beforeDFU.forImport(on:current)
            showSlot = beforeDFU.slotToRestore(on:current)
            loadMacro()
            if dirty { prompt = .apply }
        } catch { self.error = error.localizedDescription }
    }
    func revert() {
        draft = current; showSlot = nil; macroIndex = min(macroIndex, max(0,(draft?.macroCount ?? 1) - 1)); loadMacro(); assigningMacro = nil
    }
    func loadMacro() {
        guard let a = try? draft?.macros(), a.indices.contains(macroIndex) else { macroText = ""; return }
        macroText = Macro.describe(a[macroIndex])
    }
    @discardableResult func stageMacro() -> Bool {
        guard macroEditing else { return true }
        do {
            try draft?.setMacro(macroIndex,bytes: Macro.encode(macroText))
            loadMacro()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func select(_ p: Page) {
        if stageMacro() { assigningMacro = nil; page = p }
    }
    func apply() {
        guard let old = current, let new = draft, available else { return }
        let expected = usb, slot = showSlot
        flashPort = nil; flashRevision = nil; flashStatus = ""
        stale = true
        work("Applying and checking changes…", {
            try VIA.connected(expected, writing: true) { via in
                try via.apply(old: old, new: new, showSlot: slot) { p in
                    try p.save(to: Self.backupURL("Before edit"))
                }
            }
        }) { value in
            self.stale = false; self.current = value; self.beforeDFU = nil; self.revert()
            if let slot, value.customFirmware != nil { self.say("Settings and color slot \(slot + 1) verified") }
            else { self.say(slot == nil ? "Settings verified" : "Settings verified and slot display requested") }
        }
    }
    func save() {
        guard stageMacro(), let draft else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "5075B VIA.json"
        if panel.runModal() == .OK, let url = panel.url {
            do { try draft.save(to: url); say("Profile exported") } catch { self.error = error.localizedDescription }
        }
    }
    func choose(_ ext: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }
    func load(_ url: URL) {
        do {
            if url.pathExtension.lowercased() == "bin" {
                if prompt == .flash { prompt = nil }
                firmware = nil
                let selected = try Firmware(url:url)
                firmware = selected
                if let layout = FactoryLayout(image:selected) { factory = layout }
                page = .firmware
            } else if let old = current {
                guard !dirty else { throw Issue("Apply or discard your pending edits before opening a backup.") }
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 150_000 else { throw Issue("This file is too large for a keyboard profile.") }
                let candidate = try JSONDecoder().decode(Profile.self, from: Data(contentsOf: url))
                draft = try candidate.forImport(on:old)
                showSlot = candidate.slotToRestore(on:old)
                loadMacro(); assigningMacro = nil
                say(dirty ? "Profile loaded for review" : "This profile matches the keyboard")
            }
        } catch { self.error = error.localizedDescription }
    }
    func useFactory(layers: Set<Int>, keys: Bool, dial: Bool, colors: Bool) {
        guard let source = factory, let p = current, !dirty, available else { return }
        do {
            draft = try source.restoring(p, layers:layers, includeKeys:keys, includeDial:dial, includeColors:colors)
            if dirty { prompt = .apply }
            else { say("These settings already match the factory tables") }
        } catch { self.error = error.localizedDescription }
    }
    func enterDFU() {
        guard canEnterDFU, let p = current, let factory else { return }
        let expected = usb
        work("Requesting DFU mode…", {
            try VIA.connected(expected, writing:true) { try $0.enterBootloader(matching:p, reference:factory) }
        }) {
            self.flashStatus = "DFU requested. Wait for the bootloader before continuing."
        }
    }
    func prepare() {
        guard available, !dirty, usb.loaders == 0, let current else { return }
        let expected = usb
        work("Saving settings before DFU…", {
            let check = try VIA.connected(expected) { try $0.read() }
            guard check == current else { throw Issue("Settings have changed. Reload first.") }
            try check.save(to: Self.backupURL("Before DFU"))
        }) { _ in
            self.beforeDFU = nil
            self.awaitingReturn = nil
            self.flashPort = expected.port; self.flashRevision = expected.revision
            self.flashStatus = "Settings backed up. Keep the same cable and USB port."
        }
    }
    func backupFirmware() {
        guard let port = flashPort, let revision = flashRevision else { return }
        work("Reading and comparing two firmware copies…", {
            try Updater().backup(port: port, to: Self.backupURL("Firmware",ext:"bin"), expectedRevision:revision)
        }) { image in
            self.flashStatus = "Two reads matched. Firmware saved to Backups · SHA-256 " + String(image.digest.prefix(12)) + "…"
        }
    }
    func restart() {
        guard let port = flashPort else { return }
        work("Restarting controller…", { try Updater().restart(port: port) }) {
            self.flashStatus = "Restart requested. Waiting for USB…"
        }
    }
    func restoreFirmware(confirmedLoader: USB?) {
        guard confirmedLoader == usb, canRestore, let ticket = recovery else { return }
        work("Restoring the original firmware…", {
            try Updater().restore(ticket) { _ in }
        }) {
            self.recovery = nil
            self.firmware = nil
            self.flashStatus = "Original firmware verified. Waiting for the keyboard to restart."
        }
    }
    func flash(confirmedLoader: USB?) {
        guard let confirmedLoader, confirmedLoader == usb, canFlash, let image = firmware,
              let port = flashPort, let revision = flashRevision else { return }
        flashStatus = ""
        let post: (String) -> Void = { [weak self] message in DispatchQueue.main.async { if self?.busy != nil { self?.busy = message } } }
        work("Preparing firmware backup…", {
            try Updater().install(image, port: port, backupURL: Self.backupURL("Before flash",ext:"bin"),
                                  expectedRevision: revision, expectedLoader: confirmedLoader, progress: post)
        }) {
            self.flashStatus = "Image verified. Waiting for the keyboard to restart."
            self.firmware = nil
        }
    }
}
