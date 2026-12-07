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
    @State private var page = 0
    @State private var pickingAccent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    MikuHero(kicker: page == 0 ? NSLocalizedString("Hello there...", comment: "") : NSLocalizedString("Look and feel", comment: ""),
                             title: page == 0 ? NSLocalizedString("Settings", comment: "") : "Miku's Wardrobe",
                             subtitle: page == 0 ? NSLocalizedString("Welcome to the settings menu, please select...", comment: "")
                                                 : NSLocalizedString("Let's dress up Miku to make her even cuter!", comment: "")) { EmptyView() } footer: {
                        GlassPill(text: "v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")).padding(.top, 4)
                    }.character()

                    HStack(spacing: 0) {
                        tabButton("Settings", 0)
                        tabButton("Miku's Wardrobe", 1)
                    }
                    .padding(4).background(p.softPanel, in: Capsule())
                    .overlay(Capsule().stroke(p.surfaceVariant.opacity(0.5), lineWidth: 1))
                    .padding(.horizontal, 16)

                    if page == 0 {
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
                    group("Misc") {
                        row("doc.text") { NavigationLink("Logs") { LogsView() } }
                        row("info.circle") { NavigationLink("About") { AboutView() } }
                    }
                    } else {
                    group("Theme") {
                        row("paintpalette") {
                            Button { pickingAccent = true } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("Theme").foregroundStyle(p.onSurface)
                                        Text("Choose the accent color yourself").font(.caption).foregroundStyle(p.onSurfaceVariant)
                                    }
                                    Spacer()
                                    Circle().fill(s.accentHex == 0 ? p.primary : Color(hex: UInt32(s.accentHex))).frame(width: 34, height: 34)
                                }
                            }.buttonStyle(.plain)
                        }
                        row("moon") { Picker("Night mode", selection: bind(\.nightMode)) {
                            Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") } }
                        row("circle.lefthalf.filled") { Toggle("True black", isOn: bind(\.trueBlack)) }
                    }
                    group("Display") {
                        row("photo") { Picker("Banner", selection: $bannerKey) {
                            ForEach(["home","stage","theme","author","sheet","selected","image_about","image","splash","lakeside","profile"], id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) } } }
                        row("person.crop.rectangle") { Picker("Settings Banner Character", selection: $characterKey) {
                            ForEach(["miku_v6","miku_v2","miku_v3","miku_v4","image_2"], id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) } } }
                        row("pencil") { VStack(alignment: .leading) {
                            Text("Header name")
                            TextField("master", text: bind(\.userName)).font(.subheadline).foregroundStyle(p.onSurfaceVariant)
                        } }
                        row("bold") { Toggle("Use Bold Text", isOn: bind(\.boldText)) }
                        row("textformat.size") { VStack(alignment: .leading) {
                            HStack { Text("Change Font Size"); Spacer(); Text("\(Int(s.fontScale * 100))%").font(.caption.weight(.bold))
                                .padding(.horizontal, 10).padding(.vertical, 3).background(p.primary, in: Capsule()).foregroundStyle(p.onPrimary) }
                            Slider(value: bind(\.fontScale), in: 0.8...1.3, step: 0.05)
                        } }
                    }
                    group("Bottom bar") {
                        row("rectangle.split.2x1") { Toggle("Double column profile list", isOn: bind(\.doubleColumnProfiles)) }
                        row("snowflake") { Toggle("Snowflakes Animation", isOn: bind(\.showSnowflakes)) }
                        row("hand.tap") { Toggle("Haptic feedback", isOn: bind(\.hapticFeedback)) }
                    }
                    group("Opsional") {
                        row("rectangle.on.rectangle") { Toggle("Show splash screen", isOn: bind(\.showSplash)) }
                    }
                    }
                }.padding(.bottom, 12)
            }
            .background(p.surface).navigationBarHidden(true)
            .sheet(isPresented: $pickingAccent) { accentPicker }
        }
    }

    private func tabButton(_ title: String, _ i: Int) -> some View {
        Button { withAnimation(.snappy) { page = i } } label: {
            Text(NSLocalizedString(title, comment: "")).font(.body.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(page == i ? p.primary : .clear, in: Capsule())
                .foregroundStyle(page == i ? p.onPrimary : p.onSurface)
        }.buttonStyle(.plain)
    }

    private static let accents: [UInt32] = [0xFFB1A0, 0xFFADBE, 0xFFAAD7, 0xF7A8FF, 0xD2BCFF, 0xBAC3FF, 0xA0C9FF, 0x8CCDFF,
                                            0x4DDEFF, 0x67D9C9, 0x7DDE7A, 0xAAE667, 0xF3FF9E, 0xD4C56E, 0xE8BF6A, 0xFFB870,
                                            0xFFB19C, 0xE8B8A8, 0xC6C6C6, 0xAFCBDD]

    private var accentPicker: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 4), spacing: 18) {
                    ForEach(Self.accents, id: \.self) { c in
                        Button { s.accentHex = Int(c); pickingAccent = false } label: {
                            Circle().fill(Color(hex: c)).frame(height: 64)
                                .overlay(Circle().stroke(p.onSurface, lineWidth: Int(c) == s.accentHex ? 3 : 0))
                        }.buttonStyle(.plain)
                    }
                    Button { s.accentHex = 0; pickingAccent = false } label: {
                        Circle().fill(MikuPalette.dark.primary).frame(height: 64)
                            .overlay(Text("Default").font(.caption2.weight(.bold)).foregroundStyle(.black))
                    }.buttonStyle(.plain)
                }.padding(24)
            }
            .navigationTitle("Theme").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { pickingAccent = false } } }
        }
        .presentationDetents([.medium, .large])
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
