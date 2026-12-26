import SwiftUI
import AkkoCore

struct FactoryCard: View {
    @EnvironmentObject var device: Device
    @State private var keys = true
    @State private var dial = true
    @State private var colors = false
    @State private var layer = -1

    var body: some View {
        Card {
            HStack {
                Heading("Factory assignments", "arrow.uturn.backward")
                Spacer()
                Badge("From firmware backup · \(FactoryLayout.buildDate)",.success)
            }
            Text("Pick what to restore from the original firmware. Your macros, sleep and rollover stay intact. This uses the normal Apply changes workflow and leaves the firmware installed.").note()
            HStack(spacing:18) {
                Toggle("Keys",isOn:$keys)
                Toggle("Dial turns",isOn:$dial)
                Toggle("All color slots",isOn:$colors)
                Spacer()
                Picker("Layer",selection:$layer) {
                    Text("All layers").tag(-1)
                    ForEach(Profile.layerNames.indices,id:\.self) { i in Text(Profile.layerNames[i]).tag(i) }
                }.labelsHidden().frame(width:150).disabled(!keys && !dial)
                Button("Review defaults…") {
                    let layers = layer == -1 ? Set(Profile.layerNames.indices) : Set([layer])
                    device.useFactory(layers:layers,keys:keys,dial:dial,colors:colors)
                }.buttonStyle(ActionStyle()).disabled(!device.available || device.dirty || (!keys && !dial && !colors))
            }
            if device.dirty { Text("Apply or discard your draft before reviewing factory defaults.").note() }
        }
    }
}
