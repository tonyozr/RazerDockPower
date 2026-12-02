import SwiftUI

struct ContentView: View {
    @StateObject private var manager = ExtensionManager()
    @State private var hubs: [USBDeviceInfo] = []
    @State private var starved: [USBDeviceInfo] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Razer USB4 Dock: 1100 mA port power")
                .font(.title2.bold())
            Text("Installs a driver extension that tells macOS the dock's USB2 ports can supply 1100 mA, so bus-powered devices that need more than 500 mA get enough power.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Install driver") { manager.activate() }
                    .keyboardShortcut(.defaultAction)
                Button("Remove driver") { manager.deactivate() }
                Spacer()
                Button("Refresh status") { refresh() }
            }
            .disabled(manager.busy)

            Text(manager.status)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("Dock hubs (VIA Labs 2109:2822 / 2109:2817)").font(.headline)
            if hubs.isEmpty {
                Text("Not found. Is the dock connected?").foregroundStyle(.secondary)
            } else {
                ForEach(hubs) { hub in
                    HStack {
                        Text("\(hub.name)  \(hub.vidPid)").monospaced()
                        Spacer()
                        if let limit = hub.wakeLimit {
                            Label("\(limit) mA", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Label("default (500 mA)", systemImage: "xmark.circle").foregroundStyle(.orange)
                        }
                    }
                }
            }

            Text("Devices refused power").font(.headline)
            if starved.isEmpty {
                Text("None").foregroundStyle(.secondary)
            } else {
                ForEach(starved) { device in
                    Text("\(device.name)  \(device.vidPid): asked for \(device.failedRequest ?? 0) mA")
                        .monospaced()
                        .foregroundStyle(.red)
                }
            }
            Spacer()
            Text("Unofficial, not affiliated with Razer, VIA Labs or Apple. Use at your own risk: the driver does not check that the dock can actually deliver 1100 mA. Provided as is, without warranty (MIT License).")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .onAppear(perform: refresh)
    }

    private func refresh() {
        (hubs, starved) = DockStatus.scan()
    }
}
