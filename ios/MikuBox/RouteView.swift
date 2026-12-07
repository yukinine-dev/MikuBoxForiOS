import SwiftUI

/// RouteScreen.kt + RouteSettings: custom rules + quick presets (bypass LAN, block ads, ...).
struct RouteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: AppSettings
    @Environment(\.miku) private var p
    @State private var editing: RouteRule?
    @State private var creating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    MikuHero(kicker: "MikuBox", title: "Route", subtitle: NSLocalizedString("Route settings", comment: "")) {
                        GlassIconButton(systemImage: "plus") { creating = true }
                    } footer: {
                        HStack(spacing: 8) {
                            GlassPill(text: "\(store.rules.filter(\.enabled).count) / \(store.rules.count)")
                        }.padding(.top, 6)
                    }
                    SoftCard {
                        HStack(spacing: 12) {
                            Image(systemName: "info").font(.system(size: 16, weight: .bold)).foregroundStyle(p.primary)
                                .frame(width: 38, height: 38).background(p.primaryContainer, in: Circle())
                            Text("Make sure you have read the documentation before adding custom rules. Rules apply while the VPN is connected.")
                                .font(.subheadline).foregroundStyle(p.onSurface)
                        }
                    }.padding(.horizontal, 16)
                    SoftCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("Bypass LAN", isOn: Binding(get: { settings.bypassLanInCore }, set: { settings.bypassLanInCore = $0 }))
                            Divider()
                            presetRow("Block ADs", icon: "xmark.shield", preset: Presets.ads)
                            presetRow("Bypass China (domains + IPs)", icon: "globe.asia.australia", preset: Presets.cn)
                            presetRow("Block QUIC", icon: "nosign", preset: Presets.quic)
                        }
                    }.padding(.horizontal, 16)

                    let sorted = store.rules.sorted { $0.userOrder < $1.userOrder }
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { i, r in
                        SoftCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 8) {
                                            Text(r.name.isEmpty ? summary(r) : r.name).font(.headline).foregroundStyle(p.onSurface).lineLimit(1)
                                            Text(label(r.outbound)).font(.caption.weight(.bold))
                                                .padding(.horizontal, 10).padding(.vertical, 4)
                                                .background(badgeBG(r.outbound), in: Capsule())
                                                .foregroundStyle(badgeFG(r.outbound))
                                        }
                                        Text(detail(r)).font(.subheadline).foregroundStyle(p.onSurfaceVariant).lineLimit(4)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(get: { r.enabled }, set: { var x = r; x.enabled = $0; store.updateRule(x) }))
                                        .labelsHidden()
                                }
                                Divider()
                                HStack(spacing: 8) {
                                    squareButton("chevron.up", enabled: i > 0) { move(sorted, i, -1) }
                                    squareButton("chevron.down", enabled: i < sorted.count - 1) { move(sorted, i, 1) }
                                    Spacer()
                                    Button { editing = r } label: {
                                        Label("Edit", systemImage: "pencil").font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 16).frame(height: 42)
                                            .background(p.primaryContainer, in: Capsule()).foregroundStyle(p.onPrimaryContainer)
                                    }.buttonStyle(.plain)
                                    Button { store.deleteRule(r) } label: {
                                        Image(systemName: "trash").foregroundStyle(p.error).frame(width: 46, height: 42)
                                            .background(p.error.opacity(0.18), in: Capsule())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.padding(.horizontal, 16)
                    }
                }.padding(.vertical, 8)
            }
            .background(p.surface).navigationBarHidden(true)
            .sheet(isPresented: $creating) { RuleEditView(rule: nil) }
            .sheet(item: $editing) { RuleEditView(rule: $0) }
        }
    }

    private func presetRow(_ title: String, icon: String, preset: RouteRule) -> some View {
        let on = store.rules.contains { $0.name == preset.name }
        return Toggle(isOn: Binding(get: { on }, set: { v in
            if v { store.addRule(preset) } else { store.rules.filter { $0.name == preset.name }.forEach { store.deleteRule($0) } }
        })) { Label(title, systemImage: icon) }
    }

    private func summary(_ r: RouteRule) -> String {
        [r.domains, r.ip, r.ruleSets, r.port].map { $0.listByLineOrComma().prefix(3).joined(separator: ", ") }
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func detail(_ r: RouteRule) -> String {
        var lines: [String] = []
        let d = r.domains.listByLineOrComma().prefix(3).joined(separator: ", "); if !d.isEmpty { lines.append(d) }
        let i = r.ip.listByLineOrComma().prefix(3).joined(separator: ", "); if !i.isEmpty { lines.append(i) }
        let rs = r.ruleSets.listByLineOrComma().prefix(3).joined(separator: ", "); if !rs.isEmpty { lines.append(rs) }
        if !r.port.isEmpty { lines.append("dst port: " + r.port) }
        if !r.network.isEmpty { lines.append("network: " + r.network) }
        if !r.protocols.isEmpty { lines.append("protocol: " + r.protocols) }
        return lines.joined(separator: "\n")
    }
    private func badgeBG(_ o: RuleOutbound) -> Color { o == .proxy ? p.primary : o == .bypass ? p.secondaryContainer : Color(hex: 0x93000A) }
    private func badgeFG(_ o: RuleOutbound) -> Color { o == .proxy ? p.onPrimary : o == .bypass ? p.onSurface : Color(hex: 0xFFDAD6) }
    private func squareButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(p.onSurface.opacity(enabled ? 0.9 : 0.3))
                .frame(width: 46, height: 42).background(p.surfaceVariant.opacity(0.35), in: Capsule())
        }.buttonStyle(.plain).disabled(!enabled)
    }
    private func move(_ sorted: [RouteRule], _ i: Int, _ d: Int) {
        var a = sorted[i], b = sorted[i + d]
        swap(&a.userOrder, &b.userOrder)
        store.updateRule(a); store.updateRule(b)
    }
    private func label(_ o: RuleOutbound) -> String { o == .proxy ? "Proxy" : o == .bypass ? "Bypass" : "Block" }
    private func color(_ o: RuleOutbound) -> Color { o == .proxy ? p.primary : o == .bypass ? p.success : p.error }

    enum Presets {
        static let ads = RouteRule(name: "Block ADs", domains: "geosite:category-ads-all", outbound: .block)
        static let cn = RouteRule(name: "Bypass China", domains: "geosite:cn", ip: "geoip:cn\ngeoip:private", outbound: .bypass)
        static let quic = RouteRule(name: "Block QUIC", network: "udp", protocols: "quic", outbound: .block)
    }
}

struct RuleEditView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let rule: RouteRule?
    @State private var r = RouteRule()

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Route Name", text: $r.name) }
                Section("Outbound") {
                    Picker("Outbound", selection: $r.outbound) {
                        Text("Proxy").tag(RuleOutbound.proxy); Text("Bypass").tag(RuleOutbound.bypass); Text("Block").tag(RuleOutbound.block)
                    }.pickerStyle(.segmented)
                }
                Section {
                    editor("Domains", $r.domains, "domain:example.com\nfull:www.example.com\nkeyword:ads\nregexp:^.*\\.cn$\ngeosite:cn")
                    editor("IP / CIDR", $r.ip, "10.0.0.0/8\ngeoip:cn\ngeoip:private")
                    TextField("Port (80, 443, 1000-2000)", text: $r.port)
                    Picker("Network", selection: $r.network) {
                        Text("Any").tag(""); Text("TCP").tag("tcp"); Text("UDP").tag("udp")
                    }
                    TextField("Protocol (http, tls, quic…)", text: $r.protocols)
                    editor("Rule sets", $r.ruleSets, "geosite:google\ngeoip:us")
                } header: { Text("Match") } footer: { Text("One entry per line. geosite:/geoip: use sing-box rule-sets downloaded on first connect.") }
                Toggle("Enabled", isOn: $r.enabled)
            }
            .navigationTitle(rule == nil ? "Create Route" : "Edit Route").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if rule == nil { store.addRule(r) } else { store.updateRule(r) }; dismiss() }
                }
            }
            .onAppear { if let rule { r = rule } }
        }
    }

    private func editor(_ title: String, _ text: Binding<String>, _ hint: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text).frame(minHeight: 70).font(.system(.footnote, design: .monospaced))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if text.wrappedValue.isEmpty { Text(hint).font(.caption2).foregroundStyle(.tertiary) }
        }
    }
}
