import SwiftUI
import AkkoCore

extension Color {
    init(rgb: Int) { self.init(red: Double(rgb >> 16 & 255)/255, green: Double(rgb >> 8 & 255)/255, blue: Double(rgb & 255)/255) }
    static let iris = Color(rgb: 0x684AD7)
    static let ink = Color(rgb: 0x252535)
    static let steel = Color(rgb: 0x676978)
    static let canvas = Color(rgb: 0xF7F7FA)
    static let line = Color(rgb: 0xE2E2EB)
    static let lilac = Color(rgb: 0xEDE9FF)
    static let success = Color(rgb: 0x168563)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 15) { content() }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.025),radius: 3,y: 2)
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false
    var danger = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).lineLimit(1)
            .foregroundStyle(primary ? Color.white : Color.ink)
            .padding(.horizontal,14).frame(height: 33)
            .background(primary ? (danger ? Color.red : Color.iris) : .white,in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(primary ? Color.clear : Color.line))
            .opacity(enabled ? configuration.isPressed ? 0.72 : 1 : 0.48)
    }
}
struct Badge: View {
    let title: String
    var tone: Color = .iris
    init(_ title: String, _ tone: Color = .iris) { self.title = title; self.tone = tone }
    var body: some View {
        Text(title).font(.system(size: 11,weight: .semibold)).foregroundStyle(tone)
            .padding(.horizontal,9).padding(.vertical,4).background(tone.opacity(0.09), in: Capsule())
    }
}
struct Heading: View {
    var title: String
    var icon: String
    init(_ title: String, _ icon: String) { self.title = title; self.icon = icon }
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(Color.iris).frame(width: 20)
            Text(title).font(.system(size: 16, weight: .semibold))
        }
    }
}
extension View {
    func note() -> some View {
        self.font(.system(size: 13)).foregroundStyle(Color.steel).lineSpacing(3).fixedSize(horizontal: false,vertical: true)
    }
    func smallLabel() -> some View {
        self.font(.system(size: 10,weight: .bold)).tracking(1).foregroundStyle(Color.steel)
    }
}
struct Segments: View {
    let names: [String]
    @Binding var index: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(names.indices, id:\.self) { i in
                Button {
                    index = i
                } label: {
                    Text(names[i]).font(.system(size: 12,weight: .semibold))
                        .padding(.horizontal,13).frame(height: 27)
                        .foregroundStyle(i == index ? Color.iris : Color.steel)
                        .background(i == index ? Color.white : .clear,in: RoundedRectangle(cornerRadius: 7))
                        .shadow(color: .black.opacity(i == index ? 0.07 : 0),radius: 1,y: 1)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(3).background(Color(rgb:0xEAEAF1),in: RoundedRectangle(cornerRadius: 10))
    }
}
struct Placeholder: View {
    @EnvironmentObject var device: Device
    var body: some View {
        Card(padding: 42) {
            VStack(spacing: 14) {
                Image(systemName: "cable.connector").font(.system(size: 42)).foregroundStyle(Color.iris)
                Text(device.usb.boards > 1 ? "Connect one keyboard" : "Connect your 5075B VIA")
                    .font(.title2.bold())
                Text("Use a USB data cable, set the underside switch to the middle position and press Fn + U.").note()
                Button("Check connection") { device.reload() }.buttonStyle(ActionStyle(primary: true))
            }.frame(maxWidth: .infinity)
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var device: Device
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42,height: 42)
                Text("Akko Control").font(.system(size: 17,weight: .bold,design: .rounded))
            }.padding(.bottom,22)
            Text("KEYBOARD").smallLabel().padding(.horizontal,12).padding(.bottom,6)
            ForEach(Page.allCases, id:\.self) { p in
                if p == .backups {
                    Text("DEVICE").smallLabel().padding(.horizontal,12).padding(.top,25).padding(.bottom,6)
                }
                let active = device.page == p
                Button {
                    device.select(p)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: p.icon).font(.system(size: 15, weight: .medium)).frame(width:21)
                        Text(p.rawValue).font(.system(size: 14,weight: active ? .semibold : .medium))
                        Spacer()
                    }
                    .foregroundStyle(active ? Color.iris : Color(rgb:0x505163))
                    .padding(.horizontal,11).frame(height: 39)
                    .background(active ? Color(rgb:0xE6E0FF) : .clear,in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            VStack(alignment: .leading,spacing:9) {
                HStack { Image(systemName:"keyboard").foregroundStyle(Color.steel); Text("5075B VIA").font(.system(size: 14,weight: .semibold)) }
                HStack(spacing: 7) {
                    Circle().fill(device.available ? Color.success : .orange).frame(width: 7,height: 7)
                    Text(device.connection).font(.system(size:12,weight:.medium))
                }.foregroundStyle(Color.steel)
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.85),in: RoundedRectangle(cornerRadius: 13))
        }.padding(.horizontal,15).padding(.vertical,22).frame(width: 204)
            .background(Color(rgb:0xF0F0F6))
    }
}

struct Root: View {
    @EnvironmentObject var device: Device
    @SceneStorage("shortcutLayout") private var shortcutLayout = 0
    @ViewBuilder var page: some View {
        if device.page == .firmware { FirmwarePage() }
        else if device.page == .backups { BackupsPage() }
        else if device.page == .shortcuts { CheatSheet(mac: shortcutLayout == 0) }
        else if device.draft == nil { Placeholder() }
        else {
            switch device.page {
            case .keymap: MapPage()
            case .lights: LightingPage()
            case .macros: MacrosPage()
            case .behavior: PerformancePage()
            case .tester: SwitchPage()
            default: EmptyView()
            }
        }
    }
    var body: some View {
        HStack(spacing: 0) {
            Sidebar().disabled(device.testing)
            Divider()
            VStack(alignment: .leading,spacing:0) {
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text(device.page.rawValue).font(.system(size: 27,weight:.bold,design:.rounded))
                        Text(device.page.subtitle).note()
                    }
                    Spacer()
                    if device.page == .shortcuts {
                        Text("Show").note()
                        Segments(names: ["Mac", "Windows"], index: $shortcutLayout)
                            .help("Choose which Fn shortcuts to show. The keyboard’s mode stays the same.")
                    } else {
                        if device.dirty { Button("Discard") { device.revert() }.buttonStyle(ActionStyle()) }
                        Button { device.requestReload() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(ActionStyle()).help("Read from keyboard").disabled(!device.usb.connected)
                        Button("Apply changes") {
                            if device.stageMacro() && !device.changes.isEmpty { device.prompt = .apply }
                        }.buttonStyle(ActionStyle(primary:true)).keyboardShortcut("s",modifiers:.command)
                            .disabled(!device.dirty || !device.available)
                    }
                }.disabled(device.testing).padding(.horizontal,28).padding(.top,24).padding(.bottom,20)
                if !device.available && device.draft != nil && device.page != .firmware && device.page != .shortcuts {
                    Text(device.stale ? "Reload the keyboard before applying more changes." : "Offline copy • Reconnect your keyboard to make changes.")
                        .font(.callout).foregroundStyle(.orange).padding(.horizontal,28).padding(.bottom,12)
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:18) { page }
                        .padding(.horizontal,28).padding(.bottom,22).padding(.top,1)
                        .frame(maxWidth: 1180).frame(maxWidth:.infinity)
                }.id(device.page)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .background(Color.canvas)
        }
        .disabled(device.busy != nil)
        .frame(minWidth: 1060,minHeight: 710)
        .foregroundStyle(Color.ink).tint(.iris)
        .overlay {
            if let message = device.busy {
                ZStack {
                    Color.black.opacity(0.13)
                    HStack(spacing:14) { ProgressView().controlSize(.small); Text(message).fontWeight(.medium) }
                        .padding(24).background(.regularMaterial,in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .overlay(alignment:.bottom) {
            if let note = device.notice {
                Label(note,systemImage:"checkmark.circle.fill").font(.callout.bold()).foregroundStyle(.white)
                    .padding(13).background(Color.ink,in:Capsule()).padding(.bottom,12).allowsHitTesting(false)
            }
        }
        .alert("Akko Control", isPresented: Binding(get:{device.error != nil}, set:{ if !$0 {device.error = nil} })) {
            Button("OK") {device.error = nil}
        } message: { Text(device.error ?? "") }
        .sheet(item: $device.prompt) { Confirmation(action: $0) }
        .preferredColorScheme(.light)
    }
}

struct Confirmation: View {
    @EnvironmentObject var device: Device
    let action: Prompt
    // Keep consent local to this sheet and the bootloader the user reviewed.
    @State private var confirmedLoader: USB?
    private var acknowledged: Binding<Bool> {
        Binding(get: { confirmedLoader == device.usb },
                set: { confirmedLoader = $0 ? device.usb : nil })
    }
    private var canConfirm: Bool {
        switch action {
        case .enterDFU: return device.canEnterDFU
        case .flash: return acknowledged.wrappedValue && device.canFlash
        case .restore: return acknowledged.wrappedValue && device.canRestore
        default: return true
        }
    }
    var confirmLabel: String {
        switch action {
        case .apply: return "Apply"
        case .enterDFU: return "Enter DFU"
        case .restart: return "Restart"
        case .restore: return "Restore backup"
        case .flash: return "Install firmware"
        case .reload: return "Reload"
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            if action == .enterDFU {
                Heading("Enter firmware mode?", "cable.connector")
                Text("Typing stops until you exit DFU. You can finish every step with a mouse or trackpad. Entering DFU does not install firmware.").note()
                Text("Your VIA profile was saved during preparation. The software DFU command was tested in emulation. Settings or wireless pairings could reset.").note()
            } else if action == .restore {
                Heading("Restore original firmware?", "arrow.counterclockwise")
                Text("This rewrites the controller with the backup captured immediately before the failed update. Keep the cable connected.").note()
                Text(device.recovery?.name ?? "").bold().fixedSize(horizontal: false, vertical: true)
                Toggle("I want to restore this backup to the keyboard.", isOn: acknowledged)
                    .toggleStyle(.checkbox)
            } else if action == .flash {
                Heading("Install firmware?", "exclamationmark.triangle")
                Text("Incompatible firmware can disable the keyboard. Keep the USB cable connected until verification finishes.").note()
                Text(device.firmware?.name ?? "").bold().fixedSize(horizontal: false, vertical: true)
                Toggle("I verified this file matches my keyboard’s PCB revision.", isOn: acknowledged)
                    .toggleStyle(.checkbox)
            } else if action == .apply {
                Heading("Apply to 5075B VIA?", "keyboard")
                Text(device.changes.joined(separator:"  ·  ")).font(.headline)
                AssignmentChanges()
                Text("A local backup including macro contents will be saved first. The app will read the settings back after writing them.").note()
            } else if action == .restart {
                Heading("Exit the bootloader?", "arrow.clockwise")
                Text("Restart the connected WB32 controller with its current firmware.").note()
            } else {
                Heading("Discard pending edits?", "arrow.clockwise")
                Text("Reloading replaces your draft with the keyboard’s current settings.").note()
            }
            HStack {
                Spacer()
                Button("Cancel") { device.prompt = nil }.keyboardShortcut(.cancelAction).buttonStyle(ActionStyle())
                Button(confirmLabel) {
                    guard canConfirm else { return }
                    device.prompt = nil
                    switch action {
                    case .enterDFU: device.enterDFU()
                    case .apply: device.apply()
                    case .reload: device.reload()
                    case .flash: device.flash(confirmedLoader: confirmedLoader)
                    case .restart: device.restart()
                    case .restore: device.restoreFirmware(confirmedLoader: confirmedLoader)
                    }
                }.buttonStyle(ActionStyle(primary:true,danger:action == .flash || action == .restore))
                    .disabled(!canConfirm)
            }
        }.frame(width:390).padding(25).tint(.iris).preferredColorScheme(.light)
    }
}
