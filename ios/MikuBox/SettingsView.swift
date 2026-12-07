import SwiftUI

/// SettingsScreen.kt — same categories and defaults as the Android app.
struct SettingsView: View {
    @AppStorage("banner_key") private var bannerKey = "home"
    @AppStorage("character_key") private var characterKey = "miku_v6"
    @EnvironmentObject var s: AppSettings
    @EnvironmentObject var vpn: VPNController
    @Environment(\.miku) private var p
    @State private var showLogs = false
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    MikuHero(kicker: NSLocalizedString("Hello there...", comment: ""), title: NSLocalizedString("Settings", comment: ""),
                             subtitle: NSLocalizedString("Welcome to the settings menu, please select...", comment: "")) { EmptyView() } footer: {
                        GlassPill(text: "v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")).padding(.top, 4)
                    }.character()

                    group("General settings") {
                        row("iphone.radiowaves.left.and.right") { Toggle("Auto connect", isOn: bind(\.autoConnect)) }
                        row("ladybug") { Picker("Log level", selection: bind(\.logLevel)) {
                            Text("Off").tag(0); Text("Warn").tag(1); Text("Info").tag(2); Text("Debug").tag(3); Text("Trace").tag(4) } }
                        row("viewfinder") { Toggle("Always show address", isOn: bind(\.alwaysShowAddress)) }
                        row("trash") { Toggle("Confirm before removing profile", isOn: bind(\.confirmProfileDelete)) }
                        row("speedometer") { Toggle("Show direct speed", isOn: bind(\.showDirectSpeed)) }
                    }
                    group("Route") {
                        row("network") { Toggle("Bypass LAN in core", isOn: bind(\.bypassLanInCore)) }
                        row("list.bullet.rectangle") { Toggle("Traffic sniffing", isOn: bind(\.trafficSniffing)) }
                        row("text.append") { Toggle("Resolve destination", isOn: bind(\.resolveDestination)) }
                        row("6.square") { Picker("IPv6", selection: bind(\.ipv6Mode)) {
                            Text("Disable").tag(0); Text("Enable").tag(1); Text("Prefer").tag(2); Text("Only").tag(3) } }
                        row("folder.badge.gearshape") { Picker("Rule Assets Provider", selection: bind(\.rulesProvider)) { Text("Official").tag(0) } }
                    }
                    group("DNS") {
                        row("server.rack") { VStack(alignment: .leading) {
                            Text("Remote DNS").font(.subheadline).foregroundStyle(p.onSurfaceVariant)
                            TextEditor(text: bind(\.remoteDns)).frame(minHeight: 50).font(.system(.footnote, design: .monospaced))
                                .scrollContentBackground(.hidden).textInputAutocapitalization(.never).autocorrectionDisabled()
                        } }
                        row("server.rack") { VStack(alignment: .leading) {
                            Text("Direct DNS").font(.subheadline).foregroundStyle(p.onSurfaceVariant)
                            TextEditor(text: bind(\.directDns)).frame(minHeight: 50).font(.system(.footnote, design: .monospaced))
                                .scrollContentBackground(.hidden).textInputAutocapitalization(.never).autocorrectionDisabled()
                        } }
                        row("camera.aperture") { Toggle("Enable DNS routing", isOn: bind(\.enableDnsRouting)) }
                        row("lock") { Toggle("Enable FakeDNS", isOn: bind(\.enableFakeDns)) }
                    }
                    group("VPN / TUN") {
                        row("arrow.triangle.2.circlepath") { Picker("TUN implementation", selection: bind(\.tunImplementation)) {
                            Text("gVisor").tag("gvisor"); Text("Mixed").tag("mixed"); Text("System").tag("system") } }
                        row("globe") { Stepper("MTU: \(s.mtu)", value: bind(\.mtu), in: 1280...9000, step: 100) }
                    }
                    group("Inbound settings") {
                        row("ferry") { Stepper("Mixed port: \(s.mixedPort)", value: bind(\.mixedPort), in: 1025...65535) }
                        row("point.3.connected.trianglepath.dotted") { Toggle("Allow access from LAN", isOn: bind(\.allowAccess)) }
                    }
                    group("Miscellaneous") {
                        row("rectangle.on.rectangle") { TextField("Connection Test URL", text: bind(\.connectionTestURL))
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL) }
                        row("hammer") { Toggle("Enable Clash API", isOn: bind(\.enableClashAPI)) }
                        row("lock.open") { Toggle("Allow insecure (global)", isOn: bind(\.globalAllowInsecure)) }
                        row("square.stack.3d.up") { NavigationLink("Global custom config (JSON)") { CustomConfigView() } }
                    }
                    group("Theme") {
                        row("moon") { Picker("Night mode", selection: bind(\.nightMode)) {
                            Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") } }
                        row("circle.lefthalf.filled") { Toggle("True black", isOn: bind(\.trueBlack)) }
                        row("rectangle.split.2x1") { Toggle("Double column profile list", isOn: bind(\.doubleColumnProfiles)) }
                        row("snowflake") { Toggle("Snowflakes Animation", isOn: bind(\.showSnowflakes)) }
                        row("hand.tap") { Toggle("Haptic feedback", isOn: bind(\.hapticFeedback)) }
                        row("person") { TextField("Your name (greeting)", text: bind(\.userName)) }
                        row("photo") { Picker("Banner", selection: $bannerKey) {
                            ForEach(["home","stage","theme","author","sheet","selected","image_about","image","splash","lakeside","profile"], id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) } } }
                        row("person.crop.rectangle") { Picker("Character", selection: $characterKey) {
                            ForEach(["miku_v6","miku_v2","miku_v3","miku_v4","image_2"], id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) } } }
                    }
                    group("Misc") {
                        row("doc.text") { NavigationLink("Logs") { LogsView() } }
                        row("info.circle") { NavigationLink("About") { AboutView() } }
                    }
                }.padding(.bottom, 12)
            }
            .background(p.surface).navigationBarHidden(true)
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: title)
            VStack(spacing: 0) { content() }
                .padding(.vertical, 6)
                .background(p.softPanel, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(p.surfaceVariant.opacity(0.5), lineWidth: 1))
        }.padding(.horizontal, 16)
    }

    private func row<C: View>(_ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(p.primary)
                .frame(width: 40, height: 40).background(p.primaryContainer, in: Circle())
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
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
