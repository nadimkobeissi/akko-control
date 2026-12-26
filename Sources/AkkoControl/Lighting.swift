import SwiftUI
import AkkoCore

private let effects = ["Off","Solid color","Alphas / modifiers","Vertical gradient","Horizontal gradient","Breathing","Band · saturation","Band · value","Pinwheel · saturation","Pinwheel · value","Spiral · saturation","Spiral · value","Cycle all","Cycle horizontal","Cycle vertical","Rainbow chevron","Cycle out-in","Dual out-in","Cycle pinwheel","Cycle spiral","Dual beacon","Rainbow beacon","Rainbow pinwheels","Raindrops","Jellybean raindrops","Hue breathing","Hue pendulum","Hue wave","Pixel rain","Pixel flow","Pixel fractal","Typing heatmap","Digital rain","Reactive · simple","Reactive","Reactive · wide","Reactive · multiwide","Reactive · cross","Reactive · multicross","Reactive · nexus","Reactive · multinexus","Splash","Multisplash","Solid splash","Solid multisplash","Close all"]
struct LightingPage: View {
    @EnvironmentObject var device: Device
    @State private var zone = 0
    @State private var slot = 0
    @State private var brush = Color(rgb:0x9E6BFF)
    @State private var erase = false
    var names: [String] {
        ["Backlight"] + (device.draft?.side != nil ? ["Sidelights"] : []) + ((device.draft?.slots ?? 0) > 0 ? ["Per key"] : [])
    }
    var mode: String { names.indices.contains(zone) ? names[zone] : names[0] }
    var light: Binding<Light> {
        Binding(get: { (mode == "Sidelights" ? device.draft?.side : device.draft?.main) ?? Light() },
                set: { v in
                    if mode == "Sidelights" { device.draft?.side = v }
                    else { device.draft?.main = v; device.showSlot = nil }
                })
    }
    var stock: Bool { device.draft?.stockLayout == true }
    var namesForZone: [String] {
        if mode == "Sidelights" {
            if stock { return SideEffects.names }
            var legacy = SideEffects.names
            legacy.remove(at:36)
            return legacy
        }
        var labels = effects
        if stock { labels[45] = "Per-key colors" }
        return labels
    }
    func hs(_ c: Color) -> (UInt8,UInt8) {
        let v = NSColor(c).usingColorSpace(.deviceRGB) ?? NSColor.white
        let saturation = UInt8(clamping:Int((v.saturationComponent*255).rounded()))
        if saturation == 0 { return (1,1) }
        return (UInt8(clamping:Int((v.hueComponent*255).rounded())),saturation)
    }
    func tint(_ hue: UInt8, _ saturation: UInt8, _ value: UInt8) -> Color {
        Color(hue: Double(hue)/255, saturation: Double(saturation)/255, brightness: 0.18 + Double(value)/320)
    }
    var fill: UInt16 {
        let (h,s) = hs(brush)
        return erase ? 0 : (UInt16(h)<<8) | UInt16(s)
    }
    func preview(_ index: Int) -> Color? {
        let dark = Color(rgb:0x454458)
        if mode == "Per key" {
            guard let p = device.draft, slot < p.slots else { return dark }
            let v = p.colors[slot*90 + index]
            return v == 0 ? dark : tint(UInt8(v>>8),UInt8(v&255),220)
        }
        let v = light.wrappedValue
        if v.effect == 0 { return dark }
        let cycling = mode == "Sidelights" ? (6...14).contains(v.effect) : (12...24).contains(v.effect)
        let h = cycling ? v.hue &+ UInt8((index%15)*15) : v.hue
        return tint(h,v.saturation,v.brightness)
    }
    func paint(_ index: Int) {
        guard mode == "Per key", index != 14, slot < (device.draft?.slots ?? 0) else { return }
        let v = fill
        device.draft?.colors[slot*90+index] = v
    }
    func slide(_ name: String, _ path: WritableKeyPath<Light, UInt8>) -> some View {
        let val = Binding<Double>(get:{Double(light.wrappedValue[keyPath:path])},set:{light.wrappedValue[keyPath:path] = UInt8($0.rounded())})
        return HStack {
            Text(name).frame(width:82,alignment:.leading)
            Slider(value: val,in:0...255).accessibilityLabel(name)
            Text("\(Int((val.wrappedValue*100/255).rounded()))%").monospacedDigit().foregroundStyle(Color.steel).frame(width:42,alignment:.trailing)
        }
    }
    var body: some View {
        if let p = device.draft {
            HStack {
                Segments(names:names,index:$zone)
                Spacer()
                if mode == "Per key" {
                    Segments(names:(1...max(1,p.slots)).map {"Slot \($0)"},index:$slot)
                } else { Badge("Color preview",.steel) }
            }
            if mode != "Sidelights" {
                BoardView(profile:p,layer:device.layer,paint:preview,choose:mode == "Per key" ? paint : nil).padding(.bottom,5)
            } else {
                HStack(spacing:18) {
                    ForEach(0..<2,id:\.self) { side in
                        if side == 1 {
                            Image(systemName:"keyboard").font(.system(size:36)).foregroundStyle(Color.steel)
                        }
                        HStack(spacing:6) {
                            ForEach(0..<11,id:\.self) { i in Capsule().fill(preview(i) ?? .gray).frame(height:16) }
                        }.padding(16).background(Color.ink,in:RoundedRectangle(cornerRadius:13))
                    }
                }.padding(.vertical,24)
            }
            if mode == "Per key" {
                Card {
                    HStack {
                        Heading("Paint keys","paintbrush")
                        ColorPicker("Color",selection:$brush,supportsOpacity:false).labelsHidden().onChange(of:brush){erase = false}
                        ForEach([0xFD4E53,0xF5A800,0x43D497,0x48C5FF,0x966BFA,0xF565C6,0xFFFFFF],id:\.self) { c in
                            Button { brush = Color(rgb:c); erase = false } label: {
                                Circle().fill(Color(rgb:c)).frame(width:22,height:22).overlay(Circle().stroke(Color.line))
                            }.buttonStyle(.plain)
                        }
                        Toggle("Erase",isOn:$erase).toggleStyle(.button)
                        Spacer()
                        Button(erase ? "Clear slot" : "Fill slot") {
                            guard var p = device.draft, slot < p.slots else { return }
                            for key in Position.layout where key.id != 14 { p.colors[slot*90+key.id] = fill }
                            device.draft = p
                        }.buttonStyle(ActionStyle())
                    }
                    if let status = device.current?.customFirmware {
                        Text(status.recording ? "Finish recording colors on the keyboard and reload before editing." :
                            (device.current?.main.effect == 45 ? "The keyboard is displaying slot \(status.slot + 1)." : "The keyboard has slot \(status.slot + 1) selected. Displaying it enables the backlight.")).note()
                    } else {
                        Text(p.stockLayout ? "Choose Display slot to refresh the pattern after editing. This firmware cannot confirm the selected slot." : "Select a color and click keys to paint this slot.").note()
                    }
                    Toggle("Display slot \(slot+1) on the keyboard when applying",isOn:Binding(
                        get:{device.showSlot == slot}, set:{device.showSlot = $0 ? slot : nil} ))
                    if let s = device.showSlot, s != slot { Text("Slot \(s+1) is queued for display.").note() }
                }
            } else {
                Card {
                    HStack(spacing:24) {
                        VStack(alignment:.leading,spacing:16) {
                            Picker("Effect",selection:light.effect) {
                                ForEach(namesForZone.indices,id:\.self) { i in Text(namesForZone[i]).tag(UInt8(i)) }
                                if Int(light.wrappedValue.effect) >= namesForZone.count {
                                    Text("Firmware effect \(light.wrappedValue.effect)").tag(light.wrappedValue.effect)
                                }
                            }.frame(maxWidth:320)
                            ColorPicker("Base color",selection: Binding(get:{
                                let v = light.wrappedValue
                                return tint(v.hue,v.saturation,255)
                            },set:{
                                let pair = hs($0)
                                var v = light.wrappedValue
                                v.hue = pair.0; v.saturation = pair.1; light.wrappedValue = v
                            }),supportsOpacity:false)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        Divider().frame(height:70)
                        VStack(spacing:12) {
                            slide("Brightness",\.brightness)
                            if mode == "Sidelights" && stock {
                                HStack {
                                    Text("Interval").frame(width:82,alignment:.leading)
                                    Spacer()
                                    if let interval = SideEffects.interval(light.wrappedValue.effect) {
                                        Badge("\(interval) ms per step")
                                    } else { Badge("Static",.steel) }
                                }
                            } else {
                                slide("Speed",\.speed)
                            }
                        }.frame(maxWidth:.infinity)
                    }
                    if mode == "Sidelights" && stock {
                        Text("Each sidelight effect has a fixed speed. Choose a numbered variation to change the timing. Some modes also set their own colors.").note()
                    } else if mode == "Backlight" && stock && p.main.effect == 45 {
                        Text("Select a color slot in Per key to choose which pattern to display.").note()
                    } else {
                        Text("Some effects use their own colors or fixed speeds.").note()
                    }
                }
            }
        }
    }
}
