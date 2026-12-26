import Combine
import SwiftUI
import AkkoCore

@main @MainActor
struct AkkoControlApp: App {
    @NSApplicationDelegateAdaptor(WindowManager.self) var manager
    @StateObject private var device = Device()
    private let events = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    init() {
        let args = CommandLine.arguments
        if args.contains("--inspect") {
            do {
                let usb = USB.scan()
                guard usb.connected else { throw Issue("Connect one 5075B VIA via USB.") }
                let p = try VIA.connected(usb) { try $0.read() }
                print(String(format: "Akko 5075B VIA   342D:E4D7   USB revision 0x%04X   VIA 12", p.revision))
                if let status = p.customFirmware {
                    print("Firmware  \(status.name)")
                    print("Per-switch debounce  \(status.pressMS) ms press, \(status.releaseMS) ms release")
                    print("Selected color slot  \(status.slot + 1)")
                } else {
                    print("Firmware release  " + (p.firmware == 0 ? "not reported" : String(format: "0x%08X",p.firmware)))
                    print("Debounce  " + (p.debounce.map { "\($0) ms" } ?? "not exposed"))
                }
                if let nkro = p.nkro { print("USB rollover  " + (nkro ? "N-key" : "6-key")) }
                print("\(p.layers) layers, \(p.knob?.count ?? 0) dial assignments, \(p.macroCount) macros (\(p.macroData.count) bytes), \(p.slots) color slots")
                print("Sidelights  \(p.side != nil)    Wireless sleep  \(p.sleep.map { p.sleepLabels[Int($0)] } ?? "unavailable")")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
    }

    var body: some Scene {
        Window("Akko Control", id: "keyboard") {
            Root().environmentObject(device)
                .onAppear {
                    manager.device = device
                    if CommandLine.arguments.contains("--shortcuts") { device.page = .shortcuts }
                    device.start()
                    #if DEBUG
                    if let i = CommandLine.arguments.firstIndex(of: "--preview"), i+1 < CommandLine.arguments.count {
                        manager.preview(to: URL(fileURLWithPath: CommandLine.arguments[i+1]))
                    }
                    #endif
                }
                .onReceive(events) { _ in device.poll() }
                .onChange(of: device.busy) {
                    NSApp.windows.first(where: { $0.title == "Akko Control" })?
                        .standardWindowButton(.closeButton)?.isEnabled = device.busy == nil
                }
                .interactiveDismissDisabled(device.busy != nil)
                .dismissalConfirmationDialog(device.recovery == nil ? "Discard pending edits?" : "Close and lose the in-session firmware restore option?", shouldPresent: device.dirty || device.recovery != nil) {
                    Button("Discard and close",role:.destructive) {
                        device.recovery = nil
                        device.revert()
                        NSApp.terminate(nil)
                    }
                    Button("Keep editing",role:.cancel) {}
                }
        }
        .defaultSize(width: 1130, height: 840)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .help) {
                Button("Keyboard cheat sheet") { device.select(.shortcuts) }
                    .keyboardShortcut("/")
                    .disabled(device.testing || device.busy != nil || device.prompt != nil)
                Link("5075B VIA manual", destination: CheatSheet.manual)
            }
            CommandGroup(replacing:.newItem) {
                Button("Read from keyboard") { device.requestReload() }
                    .keyboardShortcut("r")
                    .disabled(device.testing || device.busy != nil || !device.usb.connected || device.prompt != nil)
                Button("Export profile…") { device.save() }
                    .keyboardShortcut("e",modifiers:[.command,.shift])
                    .disabled(device.testing || device.busy != nil || device.draft == nil || device.prompt != nil)
            }
        }
    }
}

@MainActor final class WindowManager: NSObject, NSApplicationDelegate, ObservableObject {
    weak var device: Device?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let device else { return .terminateNow }
        if device.busy != nil { NSSound.beep(); return .terminateCancel }
        if device.dirty || device.recovery != nil {
            let alert = NSAlert()
            alert.messageText = "Discard pending edits?"
            alert.informativeText = "Your changes have not been applied to the keyboard."
            if device.recovery != nil {
                alert.messageText = "End firmware recovery?"
                alert.informativeText = "Quitting closes this restore session. Your original firmware backup will remain on disk."
            }
            alert.addButton(withTitle:"Keep editing")
            alert.addButton(withTitle:"Discard and quit")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
        }
        return .terminateNow
    }

    #if DEBUG
    func preview(to folder: URL) {
        _ = Task {
            guard let device else { exit(1) }
            while device.busy != nil { try await Task.sleep(for:.milliseconds(100)) }
            guard device.draft != nil else { print(device.error ?? "No keyboard"); exit(1) }
            try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
            device.macroText = ""
            for page in Page.allCases {
                device.page = page
                try await Task.sleep(for:.milliseconds(320))
                guard let view = NSApp.windows.first(where: { $0.title == "Akko Control" })?.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { exit(2) }
                view.cacheDisplay(in:view.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])?.write(to:folder.appendingPathComponent(page.rawValue + ".png"))
            }
            exit(0)
        }
    }
    #endif
}
