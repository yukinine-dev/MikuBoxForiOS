import SwiftUI

/// SettingsScreen.kt — same categories and defaults as the Android app.
struct SettingsView: View {
    @EnvironmentObject var s: AppSettings
    @EnvironmentObject var vpn: VPNController
    @Environment(\.miku) private var p
    @State private var showLogs = false
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            Form {
                Section("General settings") {
                    Toggle("Auto connect", isOn: bind(\.autoConnect))
                    Picker("Log level", selection: bind(\.logLevel)) {
                        Text("Off").tag(0); Text("Warn").tag(1); Text("Info").tag(2); Text("Debug").tag(3); Text("Trace").tag(4)
                    }
                    Toggle("Always show address", isOn: bind(\.alwaysShowAddress))
                    Toggle("Confirm before removing profile", isOn: bind(\.confirmProfileDelete))
                    Toggle("Show direct speed", isOn: bind(\.showDirectSpeed))
                }
                Section("Route") {
                    Toggle("Bypass LAN in core", isOn: bind(\.bypassLanInCore))
                    Toggle("Traffic sniffing", isOn: bind(\.trafficSniffing))
                    Toggle("Resolve destination", isOn: bind(\.resolveDestination))
                    Picker("IPv6", selection: bind(\.ipv6Mode)) {
                        Text("Disable").tag(0); Text("Enable").tag(1); Text("Prefer").tag(2); Text("Only").tag(3)
                    }
                    Picker("Rule Assets Provider", selection: bind(\.rulesProvider)) {
                        Text("Official").tag(0)
                    }
                }
                Section("DNS") {
                    VStack(alignment: .leading) {
                        Text("Remote DNS").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: bind(\.remoteDns)).frame(minHeight: 50).font(.system(.footnote, design: .monospaced))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    VStack(alignment: .leading) {
                        Text("Direct DNS").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: bind(\.directDns)).frame(minHeight: 50).font(.system(.footnote, design: .monospaced))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Toggle("Enable DNS routing", isOn: bind(\.enableDnsRouting))
                    Toggle("Enable FakeDNS", isOn: bind(\.enableFakeDns))
                }
                Section("VPN / TUN") {
                    Picker("TUN implementation", selection: bind(\.tunImplementation)) {
                        Text("gVisor").tag("gvisor"); Text("Mixed").tag("mixed"); Text("System").tag("system")
                    }
                    Stepper("MTU: \(s.mtu)", value: bind(\.mtu), in: 1280...9000, step: 100)
                }
                Section("Inbound settings") {
                    Stepper("Mixed port: \(s.mixedPort)", value: bind(\.mixedPort), in: 1025...65535)
                    Toggle("Allow access from LAN", isOn: bind(\.allowAccess))
                }
                Section("Miscellaneous") {
                    TextField("Connection Test URL", text: bind(\.connectionTestURL))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Toggle("Enable Clash API", isOn: bind(\.enableClashAPI))
                    Toggle("Allow insecure (global)", isOn: bind(\.globalAllowInsecure))
                    NavigationLink("Global custom config (JSON)") { CustomConfigView() }
                }
                Section("Theme") {
                    Picker("Night mode", selection: bind(\.nightMode)) {
                        Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                    }
                    Toggle("True black", isOn: bind(\.trueBlack))
                    Toggle("Double column profile list", isOn: bind(\.doubleColumnProfiles))
                    Toggle("Haptic feedback", isOn: bind(\.hapticFeedback))
                    TextField("Your name (greeting)", text: bind(\.userName))
                }
                Section("Misc") {
                    NavigationLink { LogsView() } label: { Label("Logs", systemImage: "doc.text") }
                    NavigationLink { AboutView() } label: { Label("About", systemImage: "info.circle") }
                }
            }
            .scrollContentBackground(.hidden).background(p.surface)
            .navigationTitle("Settings")
        }
    }

    private func bind<T>(_ kp: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { s[keyPath: kp] }, set: { s[keyPath: kp] = $0 })
    }
}

struct CustomConfigView: View {
    @EnvironmentObject var s: AppSettings
    var body: some View {
        TextEditor(text: Binding(get: { s.globalCustomConfig }, set: { s.globalCustomConfig = $0 }))
            .font(.system(.footnote, design: .monospaced)).padding()
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle("Custom config").navigationBarTitleDisplayMode(.inline)
    }
}
