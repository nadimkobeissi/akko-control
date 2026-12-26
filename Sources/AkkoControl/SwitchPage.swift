import AkkoCore
import SwiftUI

@MainActor final class SwitchTest: ObservableObject {
    @Published var held = Set<Int>()
    @Published var checked = Set<Int>()
    @Published var stopping = false
    private var worker: Task<Void,Never>?
    private var recording = false

    func start(on device: Device) {
        guard worker == nil, device.available, device.page == .tester,
              NSApp.isActive, NSApp.keyWindow != nil, device.busy == nil else { return }
        let usb = device.usb
        recording = true
        device.testing = true
        // Keep the HID handle and its run loop on one worker thread for the entire test.
        worker = Task.detached(priority:.userInitiated) { [weak self,weak device] in
            var failure: String?
            do {
                try VIA.connected(usb) { session in
                    var previous: Set<Int> = []
                    let end = ProcessInfo.processInfo.systemUptime + 90
                    while !Task.isCancelled && ProcessInfo.processInfo.systemUptime < end {
                        let sample = try session.switches()
                        if sample.pressed != previous {
                            previous = sample.pressed
                            DispatchQueue.main.async { [weak self] in self?.show(sample) }
                        }
                        Thread.sleep(forTimeInterval:0.022)
                    }
                }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            let message = failure
            await MainActor.run { [weak self, weak device] in
                self?.recording = false
                self?.held = []
                self?.worker = nil
                self?.stopping = false
                device?.testing = false
                if let message { device?.error = message }
            }
        }
    }

    private func show(_ sample: MatrixSample) {
        guard recording else { return }
        held = sample.pressed
        checked.formUnion(held)
    }

    func stop(clear: Bool = false) {
        recording = false
        held = []
        if clear { checked = [] }
        stopping = worker != nil
        worker?.cancel()
    }
}

struct SwitchPage: View {
    @EnvironmentObject var device: Device
    @StateObject private var test = SwitchTest()
    private static let positions = Set(Position.layout.map(\.id))
    private let held = Color(rgb:0x08745F)
    private let checked = Color.iris

    func legend(_ color:Color, _ label:String) -> some View {
        HStack(spacing:6) {
            Circle().fill(color).frame(width:9,height:9)
            Text(label).font(.callout)
        }
    }
    func paint(_ key: Int) -> Color? {
        if test.held.contains(key) { return held }
        if test.checked.contains(key) { return checked }
        return Color(rgb:0x555469)
    }

    var body: some View {
        if let p = device.current {
            HStack(spacing:16) {
                legend(held,"Held · \(test.held.count)")
                legend(checked,"Tested · \(test.checked.intersection(Self.positions).count) / \(Self.positions.count)")
                Spacer()
                Button("Clear") { test.checked = test.held }.buttonStyle(ActionStyle()).disabled(test.checked.isEmpty)
                Button(device.testing ? "Stop test" : "Start test") {
                    if device.testing { test.stop() } else { test.start(on:device) }
                }.buttonStyle(ActionStyle(primary:true)).focusable(false)
                    .disabled(test.stopping || (!device.available && !device.testing))
            }
            BoardView(profile:p,layer:device.layer,paint:paint)
                .allowsHitTesting(false)
                .padding(.bottom,5)
            Card {
                HStack {
                    Heading("Switch matrix","square.grid.3x3")
                    Spacer()
                    Badge(device.testing ? "Testing" : "Stopped", device.testing ? .success : .steel)
                }
                Text("Press each key or hold several at once. The dial press counts as a switch. Rotation is separate. This tests the physical keys before remapping and USB rollover limits. Short taps between samples may be missed.").note()
                ProgressView(value:Double(test.checked.intersection(Self.positions).count),
                             total:Double(Self.positions.count)).tint(.iris)
                Text("Testing is opt-in. Keyboard shortcuts still work. The app keeps only the highlighted switches in memory. It stops after 90 seconds or when the window loses focus.").note()
            }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)) { _ in
                test.stop(clear:true)
            }
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { _ in
                test.stop(clear:true)
            }
            .onDisappear { test.stop(clear:true) }
            .onChange(of:device.usb) { test.stop(clear:true) }
        }
    }
}
