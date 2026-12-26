import SwiftUI
import AkkoCore

/// Include changes on every layer in the review, even for an imported profile.
struct AssignmentChanges: View {
    @EnvironmentObject var device: Device

    private struct Entry {
        let location: String
        let from: UInt16
        let to: UInt16
        var sensitive: Bool {
            [0x7C00,0x7C01,0x7C03].contains(to) || from == 0x7C00 ||
                (0x5221...0x5224).contains(from) || (0xA5...0xA6).contains(to)
        }
    }

    private func describe(_ code: UInt16) -> String {
        let catalog = Catalog.forProfile(device.draft)
        let info = catalog.info(code)
        return info.group == "Raw" ? info.hex : info.name
    }

    private var entries: [Entry] {
        guard let old = device.current, let new = device.draft else { return [] }
        var changes = [Entry]()
        for i in old.keys.indices where old.keys[i] != new.keys[i] {
            let position = i % 90
            let key = position == 14 ? "Dial press" : "R\(position/15+1) · C\(position%15+1)"
            changes.append(Entry(location:"\(Profile.layerNames[i/90])   \(key)",from:old.keys[i],to:new.keys[i]))
        }
        if let a = old.knob, let b = new.knob {
            for i in a.indices where a[i] != b[i] {
                changes.append(Entry(location:"\(Profile.layerNames[i/2])   Dial \(i%2 == 0 ? "↺" : "↻")", from:a[i],to:b[i]))
            }
        }
        return changes
    }

    var body: some View {
        let list = entries
        if !list.isEmpty {
            ScrollView {
                VStack(spacing:8) {
                    ForEach(list.indices,id:\.self) { i in
                        let entry = list[i]
                        HStack(spacing:6) {
                            Text(entry.location).font(.caption).foregroundStyle(Color.steel)
                            Spacer()
                            Text(describe(entry.from))
                            Image(systemName:"arrow.right").font(.caption2)
                            Text(describe(entry.to)).fontWeight(.semibold)
                        }.lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
            }.frame(height:min(180,CGFloat(list.count)*25)).padding(12)
                .background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
            if list.contains(where:\.sensitive) {
                Label("A system or layer shortcut will change. Check that you can still access Fn and the bootloader.",systemImage:"exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
