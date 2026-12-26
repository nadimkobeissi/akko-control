import SwiftUI
import AkkoCore

struct CheatSheet: View {
    static let manual = URL(string: "https://en.akkogear.com/files/5075B-VIA.pdf#page=6")!
    @EnvironmentObject private var device: Device
    let mac: Bool

    private var source: String {
        if device.current == nil { return "Factory defaults" }
        return device.available ? "USB keymap" : "Last USB read"
    }

    var body: some View {
        let guide = ShortcutGuide(mac: mac, profile: device.current)
        if let fn = guide.fn {
            Card {
                HStack {
                    Heading("Connections", "antenna.radiowaves.left.and.right")
                    Spacer()
                    Badge(source, device.available ? .success : .steel)
                }
                if fn != "Fn" {
                    Text("Your Fn key is on \(fn). The shortcuts below use its physical position.").note()
                }
                HStack(alignment: .top, spacing: 9) {
                    ForEach(guide.connections, id: \.code) { item in
                        VStack(spacing: 6) {
                            Chord(item: item, prominent: true).padding(.bottom, 4)
                            Text(item.title).font(.system(size: 14, weight: .semibold))
                            Text(item.moved ? "Remapped" : item.detail)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(item.moved ? Color.iris : Color.steel)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.canvas, in: RoundedRectangle(cornerRadius: 11))
                    }
                }
                Text("Tap a shortcut to switch. Hold a Bluetooth or 2.4 GHz shortcut for 3 seconds to pair.").note()
                if device.current?.keys != device.draft?.keys || device.current?.knob != device.draft?.knob {
                    Text("Pending keymap edits appear here after you apply them.").note()
                }
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    group("Keyboard", "keyboard", guide.keyboard)
                    Card(padding: 18) {
                        Heading("Sound & dial", "speaker.wave.2")
                        rows(guide.audio)
                        if !guide.dial.isEmpty {
                            Text(guide.dial.allSatisfy { $0.keys.count == 1 } ? "DIAL WITH OR WITHOUT FN" : "DIAL").smallLabel()
                            rows(guide.dial)
                        }
                    }
                }
                VStack(spacing: 16) {
                    group("Lighting", "lightbulb.max", guide.lighting)
                    Card(padding: 18) {
                        Heading("Function row", "fn")
                        rows(guide.functions)
                        if !guide.macTopRow.isEmpty {
                            Text("WITHOUT FN").smallLabel()
                            rows(guide.macTopRow)
                        }
                    }
                }
            }
            if !guide.other.isEmpty {
                group("Other assignments", "square.grid.2x2", guide.other)
            }
            Card(padding: 16) {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Back up your settings first. A reset erases customizations. DFU stops typing and can reset settings and wireless pairings.").note()
                        rows(guide.system)
                        if guide.system.contains(where: { $0.code == 0x7e55 }) {
                            Text("Avoid the reserved radio command. Its effect on pairings is unknown.").note()
                        }
                    }.padding(.top, 10)
                } label: {
                    Label("Reset and service shortcuts", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 14, weight: .semibold))
                }
            }
        } else {
            Card {
                Heading("Fn key unassigned", "keyboard")
                Text("The \(mac ? "Mac" : "Windows") layer has no key set to hold its Fn layer. In Keymap, assign “Hold layer \(mac ? 3 : 1)” to a key on the base layer.").note()
                if device.draft != nil {
                    Button("Open keymap") {
                        device.layer = mac ? 2 : 0
                        device.select(.keymap)
                    }.buttonStyle(ActionStyle())
                }
            }
        }
        HStack {
            Text("Shortcuts use physical key labels. Lighting and dial assignments can differ from Akko’s manual.").note()
            Spacer()
            Link("Akko manual ↗", destination: Self.manual)
        }
    }

    private func group(_ title: String, _ icon: String, _ items: [ShortcutGuide.Entry]) -> some View {
        Card(padding: 18) {
            Heading(title, icon)
            rows(items)
        }
    }

    private func rows(_ entries: [ShortcutGuide.Entry]) -> some View {
        let catalog = Catalog.forProfile(device.current)
        return VStack(spacing: 10) {
            ForEach(entries.indices, id: \.self) { i in
                let item = entries[i]
                let info = catalog.info(item.code)
                let name = info.group == "Raw" ? info.hex : info.name
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title.isEmpty ? name : item.title).font(.system(size: 13, weight: .medium))
                        if !item.keys.isEmpty && (item.moved || !item.detail.isEmpty) {
                            let hint = [item.detail, item.moved ? "Remapped" : ""].filter { !$0.isEmpty }
                            Text(hint.joined(separator: " · ")).font(.system(size: 12))
                                .foregroundStyle(item.moved ? Color.iris : Color.steel)
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Chord(item: item).fixedSize()
                }
            }
        }
    }
}

private struct Chord: View {
    let item: ShortcutGuide.Entry
    var prominent = false
    private static let compact = [
        "Left Shift": "L⇧", "Right Shift": "R⇧", "Left Ctrl": "L⌃", "Right Ctrl": "R⌃",
        "Left Alt": "L⌥", "Right Alt": "R⌥", "Left Win": "Win", "Backspace": "⌫", "Delete": "⌦",
        "Enter": "↩", "Space": "␣", "PgUp": "⇞", "PgDn": "⇟", "Caps": "⇪"
    ]

    var body: some View {
        if item.keys.isEmpty {
            Badge("Unassigned", .steel).frame(height: prominent ? 30 : 23)
        } else {
            ViewThatFits(in: .horizontal) {
                caps(item.keys).fixedSize()
                caps(item.keys.map { Self.compact[$0] ?? $0 })
            }
            .padding(.bottom, 2)
            .help(item.keys.joined(separator: " + "))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.keys.joined(separator: " plus "))
        }
    }

    private func caps(_ keys: [String]) -> some View {
        HStack(spacing: 5) {
            ForEach(keys.indices, id: \.self) { i in
                if i > 0 {
                    Image(systemName: "plus").font(.system(size: 9, weight: .medium)).foregroundStyle(Color.steel)
                }
                let face = RoundedRectangle(cornerRadius: prominent ? 7 : 6, style: .continuous)
                let accent = i == 0 && item.keys.count > 1
                Text(keys[i])
                    .font(.system(size: prominent ? 14 : 12, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, prominent ? 9 : 7)
                    .frame(minWidth: prominent ? 31 : 25, minHeight: prominent ? 29 : 22)
                    .foregroundStyle(accent ? Color.iris : Color.ink)
                    .background(accent ? Color.lilac : Color.white, in: face)
                    .overlay(face.stroke(accent ? Color.iris.opacity(0.17) : Color.line))
                    .background(face.fill(accent ? Color.iris.opacity(0.25) : Color.line).offset(y: 2))
            }
        }
    }
}
