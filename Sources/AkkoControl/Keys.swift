import SwiftUI
import AkkoCore

struct KeyInfo: Identifiable {
    let code: UInt16
    let label: String
    let name: String
    let group: String
    var id: UInt16 { code }
    var hex: String { String(format:"0x%04X", code) }
    init(_ code: UInt16, _ label: String, _ group: String, _ name: String = "") {
        self.code = code; self.label = label; self.group = group
        self.name = name.isEmpty ? label : name
    }
}
struct Catalog {
    var values: [KeyInfo]
    static let groups = ["Basic","Modifiers","Function","Media","Lighting","Layers","Macros","Akko"]
    static let standard = Catalog(extended:false)
    static let extended = Catalog(extended:true)
    static let original = Catalog(extended:false,stock:true)
    static func forProfile(_ profile: Profile?) -> Catalog {
        if profile?.stockLayout == true { return .original }
        return profile?.debounce == nil ? .standard : .extended
    }
    init(extended: Bool, stock: Bool = false) {
        var list = [KeyInfo]()
        func row(_ n: Int, _ group: String, _ labels: [String]) {
            for (i,text) in labels.enumerated() {
                let parts = text.components(separatedBy:"|")
                list.append(KeyInfo(UInt16(n+i),parts[0],group,parts.last!))
            }
        }
        row(4,"Basic",(65...90).map { String(UnicodeScalar($0)!) })
        row(30,"Basic",["1","2","3","4","5","6","7","8","9","0","Return","Esc","⌫|Backspace","Tab","Space","-","=","[","]","\\","#",";","'","\u{60}",",",".","/","Caps|Caps Lock"])
        row(73,"Basic",["Ins|Insert","Home","PgUp|Page up","Del|Forward delete","End","PgDn|Page down","→|Right","←|Left","↓|Down","↑|Up"])
        row(0,"Basic",["None|Disabled","▽|Transparent"])
        row(224,"Modifiers",["Ctrl|Left Control","Shift|Left Shift","Opt|Left Option","⌘|Left Command","Ctrl|Right Control","Shift|Right Shift","Opt|Right Option","⌘|Right Command"])
        row(0x65,"Basic",["App|Application menu"])
        row(0x700b,"Modifiers",["GUI|Toggle GUI lock"])
        row(0x7013,"Modifiers",["NKRO|Toggle N-key rollover"])
        row(58,"Function",(1...12).map { "F\($0)" } + ["Print|Print Screen","ScrLk|Scroll Lock","Pause"])
        row(104,"Function",(13...24).map { "F\($0)" })
        row(83,"Function",["Num","N /","N *","N −","N +","N Ent","N 1","N 2","N 3","N 4","N 5","N 6","N 7","N 8","N 9","N 0","N ."])
        row(0xa5,"Media",["Power|System power","Sleep|System sleep","Wake|System wake"])
        row(0xa8,"Media",["Mute","Vol +|Volume up","Vol −|Volume down","Next|Next track","Prev|Previous track","Stop","Play|Play or pause","Media","Eject","Mail","Calc|Calculator","PC|My computer","Find|Search","Web|Browser home","Back","Fwd|Forward","Stop","Reload","Fav","FF","Rew","☀ +|Brightness up","☀ −|Brightness down","Panel|Control panel","Assist|Assistant","Mission|Mission Control","Launch|Launchpad"])
        row(0x7820,"Lighting",["On/Off|Toggle lighting","Mode +","Mode −","Hue +","Hue −",
                               stock ? "Color +|Next backlight color" : "Sat +",
                               stock ? "Color −|Previous backlight color" : "Sat −",
                               "Light +","Light −","Speed +","Speed −"])
        for (start,prefix,title) in [(0x5220,"Fn","Hold layer"),(0x5260,"TG","Toggle layer"),(0x5200,"TO","Switch to layer"),(0x5280,"OS","One-shot layer")] {
            row(start,"Layers",Profile.layerNames.indices.map { "\(prefix)\($0)|\(title) \($0) · \(Profile.layerNames[$0])" })
        }
        row(0x7700,"Macros",(0..<32).map { "M\($0)|Macro \($0)" })
        row(0x7e00,"Akko",["BT 1","BT 2","BT 3"])
        row(extended ? 0x7e03 : 0x7e05,"Akko",["2.4G|Wireless receiver","USB|USB mode"])
        row(extended ? 0x7e0a : 0x7e07,"Akko",["Batt|Battery level"])
        row(0x7e09,"Akko",["Side|Side light mode"])
        row(extended ? 0x7e0d : 0x7e1f,"Akko",["Siri"])
        row(extended ? 0x7e0b : 0x7e20,"Akko",["Dir|Direction swap"])
        row(extended ? 0x7e0e : 0x7e21,"Akko",["Menu|Ctrl / App"])
        if stock {
            row(0x7e08,"Akko",["Side ⏻|Toggle sidelights"])
            row(0x7e0a,"Akko",["Side −|Previous sidelight effect","Level +|Cycle sidelight brightness","Level −|Decrease sidelight brightness","S hue +|Increase sidelight hue","S hue −|Decrease sidelight hue"])
            row(0x7e10,"Akko",["S sat −|Decrease sidelight saturation"])
            row(0x7e1e,"Akko",["Mute ↑|Mute on release"])
            row(0x7e4a,"Akko",["Slot 1|Show per-key colors 1","Slot 2|Show per-key colors 2","Slot 3|Show per-key colors 3"])
        }
        values = list
    }
    func info(_ code: UInt16) -> KeyInfo {
        if let key = values.first(where: { $0.code == code }) { return key }
        if code == 0x7c01 { return KeyInfo(code,"Restart","System","Restart controller") }
        if code == 0x7c00 { return KeyInfo(code,"DFU","System","Enter bootloader") }
        if code == 0x7c03 { return KeyInfo(code,"Reset","System","Reset EEPROM") }
        return KeyInfo(code,String(format:"%04X",code),"Raw","Custom keycode")
    }
}

struct Position: Identifiable {
    var row: Int, col: Int
    var x: CGFloat, y: CGFloat, width: CGFloat
    var id: Int { row*15+col }
    static let layout: [Position] = {
        var result = [Position]()
        func add(_ row:Int, _ col:Int, _ x:CGFloat, _ w:CGFloat = 1, _ offset:CGFloat = 0) {
            result.append(Position(row:row,col:col,x:x,y:CGFloat(row)+(row == 0 ? 0 : 0.32)+offset,width:w))
        }
        add(0,0,0)
        for col in 1...12 { add(0,col,CGFloat(col)+0.4+CGFloat((col-1)/4)*0.3) }
        add(0,13,14.25); add(0,14,15.55)
        for row in 1...3 {
            let first: CGFloat = [0,1,1.5,1.75][row]
            let last = row == 3 ? 11 : 12
            add(row,0,0,first)
            for col in 1...last { add(row,col,first+CGFloat(col-1)) }
            let start = first + CGFloat(last)
            add(row,13,start,15-start)
            add(row,14,15.55)
        }
        add(4,0,0,2.25)
        for col in 2...11 { add(4,col,0.25+CGFloat(col)) }
        add(4,12,12.25,1.5); add(4,13,14.05,1,0.18); add(4,14,15.55)
        for col in 0...2 { add(5,col,CGFloat(col)*1.25,1.25) }
        add(5,6,3.75,6.25)
        for col in 9...11 { add(5,col,CGFloat(col+1)) }
        for col in 12...14 { add(5,col,CGFloat(col)+1.05,1,0.18) }
        return result
    }()
}

struct BoardView: View {
    let profile: Profile
    let layer: Int
    var selected: Int? = nil
    var modified: Set<Int> = []
    var paint: ((Int)->Color?)? = nil
    var choose: ((Int)->Void)? = nil
    @State private var hovered: Int?
    var catalog: Catalog { .forProfile(profile) }
    var body: some View {
        GeometryReader { geo in
            let u = (geo.size.width-38)/16.55
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 19).fill(Color(rgb:0x252536)).offset(y:5)
                RoundedRectangle(cornerRadius: 19)
                    .fill(LinearGradient(colors:[Color(rgb:0x504E63),Color(rgb:0x353449)],startPoint:.top,endPoint:.bottom))
                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(Color.black.opacity(0.65),lineWidth:1))
                RoundedRectangle(cornerRadius: 13).fill(Color(rgb:0x272739)).padding(12)
                ForEach(Position.layout) { pos in
                    let i = pos.id
                    let key = catalog.info(profile.keys[layer*90+i])
                    Button { choose?(i) } label: {
                        Keycap(position:pos,info:key,size:u,active:selected==i,changed:modified.contains(i),
                               hover:hovered == i,color:paint?(i),lit:paint != nil)
                            .frame(width:u*pos.width-3,height:u-3)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Row \(pos.row+1) key \(pos.col+1), \(key.name)")
                        .help("\(key.name) · \(key.hex)").onHover { on in hovered = on && choose != nil ? i : nil }
                        .offset(x:20+u*pos.x,y:17+u*pos.y)
                }
                VStack(spacing:6) {
                    ForEach(0..<3,id:\.self) { i in
                        Circle().fill(i == 1 ? Color(rgb:0xCDBBFF) : .white.opacity(0.22))
                            .frame(width:4,height:4)
                    }
                }.offset(x:18+u*15.25,y:17+u*2.9)
            }
        }.aspectRatio(2.42,contentMode:.fit)
            .padding(.bottom,5).shadow(color: Color(rgb:0x1B1834).opacity(0.18),radius:9,y:8)
    }
}
struct Keycap: View {
    var position: Position
    var info: KeyInfo
    var size: CGFloat
    var active: Bool, changed: Bool, hover: Bool
    var color: Color?
    var lit: Bool
    var body: some View {
        let i = position.id
        let accented = [0,58].contains(i)
        let darker = position.width > 1 && i != 81 || position.col == 14 || (position.row == 0 && (5...8).contains(i)) || [73,87,88,89].contains(i)
        let face = color ?? (accented ? Color.iris : Color(rgb: darker ? 0xD6CEED : 0xF5F3FA))
        let rim = RoundedRectangle(cornerRadius: size*0.13,style:.continuous)
        ZStack {
            if i == 14 {
                Circle().fill(AngularGradient(colors:[.white,.gray,.white,.gray,.white],center:.center))
                    .overlay(Circle().fill(LinearGradient(colors:[Color(rgb:0x6C697B),Color(rgb:0x2F2D3C)],startPoint:.topLeading,endPoint:.bottomTrailing)).padding(3))
                    .overlay(Capsule().fill(.white).frame(width:2,height:size*0.2).offset(y:-size*0.27))
                    .overlay(Circle().stroke(color ?? .clear,lineWidth:lit ? 4 : 0))
            } else {
                rim.fill(face).brightness(-0.2)
                rim.fill(LinearGradient(colors:[face,face.opacity(0.91)],startPoint:.top,endPoint:.bottom))
                    .padding(.bottom,3)
                Text(info.label).lineLimit(1).minimumScaleFactor(0.61)
                    .font(.system(size:size*0.29,weight:.semibold,design:.rounded))
                    .foregroundStyle(accented || lit ? .white : Color.ink)
                    .shadow(color: .black.opacity(lit ? 0.6 : 0),radius:2)
                    .padding(.horizontal,3).padding(.bottom,4)
            }
            if changed { Circle().fill(Color.orange).frame(width:6,height:6).offset(x:size*0.28,y:-size*0.28) }
            if active || hover {
                rim.stroke(active ? Color(rgb:0x52ECD0) : .white,lineWidth:active ? 3 : 1.5).padding(-0.6)
            }
        }
    }
}

struct MapPage: View {
    @EnvironmentObject var device: Device
    @State private var group = "Basic"
    @State private var search = ""
    @State private var raw = ""
    var catalog: Catalog { .forProfile(device.draft) }
    var assigned: UInt16 {
        guard let p = device.draft else { return 0 }
        if device.key >= 90 { return p.knob?[device.layer*2+device.key-90] ?? 0 }
        return p.keys[device.layer*90+device.key]
    }
    func choose(_ index: Int) {
        device.key = index
        raw = ""
        if let n = device.assigningMacro {
            assign(0x7700 + UInt16(n))
            device.assigningMacro = nil
            device.say("Macro M\(n) assigned to draft")
        }
    }
    func assign(_ value: UInt16) {
        if device.key >= 90 { device.draft?.knob?[device.layer*2+device.key-90] = value }
        else { device.draft?.keys[device.layer*90+device.key] = value }
        raw = ""
        device.assigningMacro = nil
    }
    var matches: [KeyInfo] {
        catalog.values.filter { key in
            if key.group == "Macros" && Int(key.code - 0x7700) >= (device.draft?.macroCount ?? 0) { return false }
            return search.isEmpty ? key.group == group : (key.name+" "+key.label+" "+key.hex).localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        if let p = device.draft {
            HStack(spacing:12) {
                Text("Layer").fontWeight(.semibold)
                Segments(names:Profile.layerNames,index:$device.layer)
                Spacer()
                HStack(spacing:6) { Circle().fill(Color(rgb:0x24B89F)).frame(width:7,height:7); Text("Selected").font(.caption).foregroundStyle(Color.steel) }
            }
            if let n = device.assigningMacro {
                HStack {
                    Badge("M\(n)")
                    Text("Select a key or dial action for this macro.").fontWeight(.medium)
                    Spacer()
                    Button("Cancel") { device.assigningMacro = nil }
                }
            }
            let start = device.layer * 90
            let changed = Set((0..<90).filter { device.current?.keys[start+$0] != p.keys[start+$0] })
            BoardView(profile:p,layer:device.layer,selected:device.key,modified:changed,choose:choose)
                .padding(.bottom,6)
            HStack(alignment: .top,spacing:16) {
                inspector(p).frame(width:222)
                Card(padding:16) {
                    HStack {
                        Picker("Category",selection:$group) {
                            ForEach(Catalog.groups,id:\.self) { Text($0) }
                        }.labelsHidden().frame(width:126).disabled(!search.isEmpty)
                        Spacer()
                        HStack(spacing:6) {
                            Image(systemName:"magnifyingglass").foregroundStyle(Color.steel)
                            TextField("Search assignments",text:$search).textFieldStyle(.plain)
                            if !search.isEmpty { Button { search = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
                        }.padding(.horizontal,10).frame(width:200,height:28).background(Color.canvas,in:RoundedRectangle(cornerRadius:8))
                    }
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:52),spacing:6)],spacing:6) {
                            ForEach(matches) { option in
                                Button { assign(option.code) } label: {
                                    Text(option.label).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.65)
                                        .frame(maxWidth:.infinity).frame(height:29)
                                        .foregroundStyle(assigned == option.code ? Color.white : Color.ink)
                                        .background(assigned == option.code ? Color.iris : Color.canvas,in:RoundedRectangle(cornerRadius:6))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).help("\(option.name) • \(option.hex)")
                            }
                        }
                        if matches.isEmpty { Text("No matching assignments").note() }
                    }.frame(height:170).id(search+group)
                }
            }
        }
    }
    func inspector(_ p: Profile) -> some View {
        let action = catalog.info(assigned)
        let value = UInt16(raw.lowercased().hasPrefix("0x") ? String(raw.dropFirst(2)) : raw, radix:16)
        return Card(padding:16) {
            Text("ASSIGNMENT").smallLabel()
            HStack(spacing:12) {
                Text(action.label).font(.system(size:17,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.55)
                    .frame(width:52,height:46).foregroundStyle(Color.iris).background(Color.lilac,in:RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:4) {
                    Text(action.name).fontWeight(.semibold).lineLimit(2)
                    Text(action.hex).font(.system(.caption,design:.monospaced)).foregroundStyle(Color.steel)
                }
            }
            if let factory = device.factory, p.stockLayout {
                let code = device.key >= 90 ? factory.knob[device.layer*2+device.key-90] : factory.keys[device.layer*90+device.key]
                if code != assigned {
                    Button("Use factory · " + catalog.info(code).label) { assign(code) }
                        .help("Stage this assignment from the firmware backup")
                }
            }
            if p.knob != nil {
                HStack {
                    Text("Dial").font(.caption).foregroundStyle(Color.steel)
                    Spacer()
                    ForEach([90,14,91],id:\.self) { k in
                        Button { choose(k) } label: {
                            Image(systemName:k == 90 ? "arrow.counterclockwise" : k == 91 ? "arrow.clockwise" : "button.horizontal")
                                .frame(width:32,height:26)
                                .background(k == device.key ? Color.lilac : Color.canvas,in:RoundedRectangle(cornerRadius:6))
                        }.help(k == 90 ? "Counterclockwise" : k == 91 ? "Clockwise" : "Press").buttonStyle(.plain)
                    }
                }
            }
            Divider()
            HStack {
                TextField("Hex keycode",text:$raw).textFieldStyle(.roundedBorder)
                    .onSubmit { if let value { assign(value) } }
                Button("Set") { if let value { assign(value) } }.disabled(value == nil)
            }
        }
    }
}
