import SwiftUI
import AkkoCore

struct PerformancePage: View {
    @EnvironmentObject var device: Device
    var body: some View {
        if let p = device.draft {
            Card {
                HStack {
                    Heading("Key sensitivity", "waveform.path.ecg")
                    Spacer()
                    if let ms = p.debounce { Badge("\(ms) ms") }
                    else if let status = p.customFirmware { Badge("\(status.pressMS) ms press · \(status.releaseMS) ms release",.iris) }
                    else { Badge("Unavailable over VIA",.steel) }
                }
                Text("Debounce filters brief electrical chatter from the switches. Higher values can prevent duplicate presses and add delay.").note()
                if p.debounce != nil {
                    Slider(value:Binding(get:{Double(device.draft?.debounce ?? 5)}, set:{device.draft?.debounce = UInt8($0)}),
                           in:1...20,step:1).accessibilityLabel("Debounce in milliseconds")
                    HStack { Text("1 ms · Faster"); Spacer(); Button("Use 5 ms"){device.draft?.debounce = 5}; Spacer(); Text("20 ms · More filtering") }.note()
                } else if let status = p.customFirmware {
                    Text("\(status.name) filters each switch independently. The press and release times are fixed in this build.").note()
                } else if device.hasReference {
                    Text("The original backup uses a shared 1 ms timer. The connected keyboard does not report its debounce timing over VIA.").note()
                } else {
                    Divider()
                    Text("This keyboard does not report its debounce time. Akko’s published source uses 5 ms. The 1–20 ms slider requires firmware with the experimental Akko Control extension.").note()
                    HStack {
                        Button("Review firmware") {device.page = .firmware}.buttonStyle(ActionStyle())
                        Link("Akko source ↗",destination:URL(string:"https://github.com/akkogear/qmk_firmware/blob/7adfd652014def093b982fb7f5ffd15a37e11e9a/keyboards/akko/5075b/ansi/keyboard.json#L9")!)
                    }
                }
            }
            if let mode = p.nkro {
                Card {
                    HStack {
                        Heading("USB rollover","square.stack.3d.up")
                        Spacer()
                        Segments(names:["6-key","N-key"],index: Binding(
                            get:{ device.draft?.nkro == true ? 1 : 0 },
                            set:{ device.draft?.nkro = $0 == 1 }))
                    }
                    Text(mode ? "N-key rollover lets the keyboard report more than six simultaneous keys. The setting can revert after a restart." : "6-key rollover is useful for older hosts and some KVM switches. The setting can revert after a restart.").note()
                }
            }
            if p.sleep != nil {
                Card {
                    HStack {
                        Heading("Wireless sleep","moon")
                        Spacer()
                        Picker("Idle time", selection: Binding(get:{device.draft?.sleep ?? 7}, set:{device.draft?.sleep = $0})) {
                            ForEach(p.sleepLabels.indices,id:\.self) { i in Text(p.sleepLabels[i]).tag(UInt8(i)) }
                        }.labelsHidden().frame(width:200)
                    }
                    Text("Choose how long the keyboard waits before sleeping on Bluetooth or the 2.4 GHz receiver.").note()
                    if let status = p.customFirmware {
                        Text("After five idle seconds on battery, \(status.name) sends background status updates less often. Key reports and connection checks keep their normal timing.").note()
                    }
                    HStack {
                        Button("Stage battery saver") {
                            device.draft?.stageBatterySaver()
                            device.showSlot = nil
                        }.buttonStyle(ActionStyle())
                        Text("Turns off both lighting zones and sets one-minute sleep when you apply.").note()
                    }
                }
            }
            Card {
                HStack {
                    Heading("Connection shortcuts","cable.connector")
                    Spacer()
                    Button("Open cheat sheet") { device.select(.shortcuts) }.buttonStyle(ActionStyle())
                }
                Text("Keep USB mode active while editing. The cheat sheet includes Bluetooth pairing and the 2.4 GHz receiver.").note()
            }
        }
    }
}

struct MacrosPage: View {
    @EnvironmentObject var device: Device
    @State private var byte = "28"
    @State private var delay = 100
    var body: some View {
        if let p = device.draft, let items = try? p.macros() {
            HStack(alignment:.top,spacing:16) {
                Card(padding:12) {
                    ForEach(items.indices,id:\.self) { i in
                        Button {
                            if device.stageMacro() {device.macroIndex = i; device.loadMacro()}
                        } label: {
                            HStack {
                                Text("M\(i)").monospacedDigit().fontWeight(.semibold)
                                Spacer()
                                Text(items[i].isEmpty ? "Empty" : "\(items[i].count) B").foregroundStyle(Color.steel).font(.caption)
                            }.padding(.horizontal,9).frame(height:24).background(i == device.macroIndex ? Color.lilac : .clear,in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.frame(width:138)
                VStack(spacing:16) {
                    Card {
                        HStack {
                            Heading("Macro \(device.macroIndex)","command")
                            Spacer()
                            Badge("\(p.macroBytesUsed) / \(p.macroData.count) B staged",.steel)
                        }
                        TextEditor(text:$device.macroText).font(.system(.body,design:.monospaced))
                            .scrollContentBackground(.hidden).padding(10).frame(height:135)
                            .background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.line))
                            .id(device.macroIndex)
                        HStack {
                            Picker("Key",selection:$byte) {
                                ForEach(Catalog.standard.values.filter{(4...231).contains($0.code)}) {
                                    Text($0.name).tag(String(format:"%02X",$0.code))
                                }
                            }.frame(width:165)
                            ForEach(["Tap","Down","Up"],id:\.self) { v in
                                Button(v) {device.macroText += "{\(v.lowercased()) \(byte)}"}
                            }
                            Spacer()
                            Stepper("\(delay) ms",value:$delay,in:10...9990,step:10)
                            Button("Wait") {device.macroText += "{wait \(delay)}"}
                        }
                        HStack {
                            Button("Clear") {device.macroText = ""}.buttonStyle(ActionStyle())
                            Spacer()
                            Button("Assign to key") {
                                if device.stageMacro() {device.assigningMacro = device.macroIndex; device.page = .keymap}
                            }.buttonStyle(ActionStyle())
                            Button("Stage macro") {if device.stageMacro(){device.say("Macro staged")}}
                                .buttonStyle(ActionStyle(primary:true)).disabled(!device.macroEditing)
                        }
                    }
                    Card {
                        Heading("Writing macros","text.cursor")
                        Text("Type plain ASCII or append actions with the buttons. For example, {down E3}c{up E3}{wait 100} holds Command while typing C, then waits 100 ms. Use {{ for a literal opening brace.").note()
                        Text("Use Assign to key to place M\(device.macroIndex) on a layer. Avoid secrets. Macro contents are stored unencrypted on the keyboard and in backups.").note()
                    }
                }
            }
        } else {
            Card {Text("The keyboard returned an incomplete macro buffer. Export your profile before attempting recovery.").note()}
        }
    }
}
struct BackupsPage: View {
    @EnvironmentObject var device: Device
    var body: some View {
        Card {
            Heading("Keyboard profiles","square.and.arrow.up")
            Text("Export the current draft or load a JSON profile for review. Profiles include the keymap, dial, lighting, sleep and macro contents. Only matching firmware layouts are accepted.").note()
            HStack {
                Button("Export profile…") {device.save()}.buttonStyle(ActionStyle(primary:true)).disabled(device.draft == nil)
                Button("Import profile…") {device.choose("json")}.buttonStyle(ActionStyle()).disabled(!device.available)
            }
        }
        if device.hasReference { FactoryCard() }
        Card {
            HStack {
                Heading("Local backups","clock.arrow.circlepath")
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.open(Device.directory) }.disabled(device.saved.isEmpty)
            }
            Text("Profiles are saved before each edit. A .bin file holds the controller firmware. Keep backups private.").note()
            if device.saved.isEmpty {
                Label("No automatic backups yet",systemImage:"tray").foregroundStyle(Color.steel).padding(.vertical,12)
            }
            ForEach(device.saved,id:\.self) { url in
                Divider()
                HStack {
                    Image(systemName:url.pathExtension == "bin" ? "cpu" : "doc").foregroundStyle(Color.iris)
                    Text(url.lastPathComponent).font(.system(.callout,design:.monospaced))
                    Spacer()
                    Button("Reveal") {NSWorkspace.shared.activateFileViewerSelecting([url])}
                    Button(url.pathExtension == "bin" ? "Review" : "Load") {device.load(url)}
                        .disabled(url.pathExtension == "json" && !device.available)
                }
            }
        }.onAppear { device.list() }
    }
}

struct FirmwarePage: View {
    @EnvironmentObject var device: Device
    var ready: Bool {
        guard let port = device.flashPort else { return false }
        return (try? device.usb.checkLoader(on:port)) != nil
    }
    var body: some View {
        Card {
            HStack {
                Heading("5075B VIA · ANSI","cpu")
                Spacer()
                Badge(device.connection,device.available ? .success : .steel)
            }
            HStack(spacing:32) {
                value("USB ID","342D:E4D7")
                value("USB REVISION",device.current.map { String(format:"0x%04X",$0.revision) } ?? "—")
                value("VIA PROTOCOL",device.current != nil ? "12" : "—")
                if device.hasReference { value("BACKUP BUILD",FactoryLayout.buildDate) }
                value("FIRMWARE VERSION",device.current.map { $0.customFirmware?.name ?? ($0.firmware == 0 ? "Not reported" : String(format:"0x%08X",$0.firmware)) } ?? "—")
            }
            if device.current?.customFirmware != nil {
                Text("The keyboard reported its custom firmware over VIA. The backup date refers to the original Akko image.").note()
            } else {
                Text(device.hasReference ? "The date comes from your local firmware backup. The stock firmware does not report a release number over VIA." : "USB revision and VIA protocol do not identify a firmware release. Ask your seller to confirm compatibility before flashing.").note()
            }
            HStack(spacing:20) {
                Link("Akko firmware guidance ↗",destination:URL(string:"https://en.akkogear.com/faq/how-to-recover-a-5075b-via-keyboard-after-flashing-other-wrong-firmware/")!)
                Link("Release log ↗",destination:URL(string:"https://en.akkogear.com/firmware-update-log/")!)
            }
        }
        if let recovery = device.recovery {
            Card {
                Heading("An update was interrupted","exclamationmark.triangle")
                Text("Keep the keyboard connected. Restore the verified original firmware before leaving DFU. This option is available only in the same session.").note()
                Text(recovery.name).fontWeight(.medium)
                Button("Restore backup…") { device.prompt = .restore }
                    .buttonStyle(ActionStyle(primary:true)).disabled(!device.canRestore)
            }
        } else {
            updateCard
        }
    }
    var updateCard: some View {
        Card {
            HStack {
                Heading("Local update","square.and.arrow.down")
                Badge("Experimental updater",.orange)
                Spacer()
                if !Updater.available { Badge("Open the packaged app",.orange) }
                Button("Choose .bin…"){device.choose("bin")}.buttonStyle(ActionStyle())
            }
            if let image = device.firmware {
                Text(image.name).bold()
                Text(String(format:"%d bytes • USB revision 0x%04X",image.data.count,image.revision))
                Text("SHA-256  " + image.digest).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                if image.digest == FactoryLayout.knownDigest {
                    Badge("Recognized original backup · 26 Nov 2024",.success)
                } else if let build = image.customFirmwareName {
                    Badge("\(build) · Hardware tested",.success)
                    Text("Tested on an ANSI 5075B VIA, USB revision 0002. The updater checks for the matching original or this custom firmware before writing.").note()
                } else {
                    Text("The file passed basic format and USB ID checks. Verify its origin and exact hardware revision before installing.").foregroundStyle(Color.orange).font(.callout)
                }
            } else {
                Text("Choose a trusted WB32 image for this exact board. The updater’s automated tests use simulated devices. An incompatible image can disable your keyboard.").note()
            }
            Divider()
            Text("1. Connect via USB and back up your settings. For an update, choose the .bin file while you can still type.").note()
            HStack {
                Button("Back up settings & prepare") {device.prepare()}.buttonStyle(ActionStyle())
                    .disabled(!device.available || device.dirty || device.usb.loaders != 0 || !Updater.available)
                if device.flashPort != nil { Badge("USB port recorded",.success) }
            }
            if device.hasReference && device.current?.nkro != nil {
                HStack(spacing:16) {
                    Button("Enter DFU…") { device.prompt = .enterDFU }
                        .buttonStyle(ActionStyle()).disabled(!device.canEnterDFU)
                    Text("2. Use the software command after preparing, or press Fn + Right Shift + Esc. The physical shortcut can reset settings. Keep the same port.").note()
                }
            } else {
                Text("2. After preparing, press Fn + Right Shift + Esc to enter DFU. Keep the same port and disconnect other WB32 devices.").note()
            }
            if device.usb.loaders > 0 && !ready {
                Text("Unmatched bootloader. Reconnect in normal USB mode and prepare from this app first.").font(.callout).foregroundStyle(Color.orange)
            }
            Text("3. In DFU, use your mouse or trackpad. To install, review the file, check the box and click Install firmware.").note()
            HStack {
                Button("Save firmware backup") { device.backupFirmware() }.buttonStyle(ActionStyle()).disabled(!ready)
                Button("Exit DFU") { device.prompt = .restart }.buttonStyle(ActionStyle()).disabled(!ready)
                Spacer()
                Button("Review & flash…") { device.prompt = .flash }.buttonStyle(ActionStyle(primary:true))
                    .disabled(!device.canFlash)
            }
            Text("The app saves a full backup and checks a second read before writing. It stops if the controller is protected or the reads disagree. Keep power connected until verification finishes.").note()
            if !device.flashStatus.isEmpty { Text(device.flashStatus).fontWeight(.medium).foregroundStyle(Color.iris) }
            if device.beforeDFU != nil && device.available {
                Button("Review previous settings…") { device.reviewBeforeDFU() }
                    .buttonStyle(ActionStyle()).disabled(device.dirty)
            }
        }
    }
    func value(_ label:String,_ text:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).smallLabel()
            Text(text).font(.system(.body,design:.monospaced)).fontWeight(.medium).textSelection(.enabled)
        }
    }
}
