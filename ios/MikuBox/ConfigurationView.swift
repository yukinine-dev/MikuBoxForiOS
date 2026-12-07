import SwiftUI
import UniformTypeIdentifiers

/// Main screen (ConfigurationFragment + ProfilesScreen): hero with connect button,
/// group chips, node list with latency.
struct ConfigurationView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var vpn: VPNController
    @EnvironmentObject var settings: AppSettings
    @Environment(\.miku) private var p

    @State private var selectedGroupID: UUID?
    @State private var showAdd = false
    @State private var showImportFile = false
    @State private var showLogs = false
    @State private var showAbout = false
    @State private var editing: ProxyNode?
    @State private var toast: String?
    @State private var testing = false
    @State private var deleteTarget: ProxyNode?
    @State private var query = ""

    private var group: ProxyGroup? {
        store.groups.first { $0.id == selectedGroupID } ?? store.groups.first
    }
    private var allNodes: [ProxyNode] { group.map { store.nodes(in: $0) } ?? [] }
    private var nodes: [ProxyNode] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? allNodes : allNodes.filter { $0.displayName.localizedCaseInsensitiveContains(q) || $0.server.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12, pinnedViews: []) {
                    hero
                    chips
                    subInfo
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(p.onSurfaceVariant)
                        TextField("Search", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.onSurfaceVariant) } }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(p.softPanel, in: Capsule())
                    .padding(.horizontal, 16)
                    if nodes.isEmpty {
                        emptyState
                    } else {
                        let cols = settings.doubleColumnProfiles
                            ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                            : [GridItem(.flexible())]
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(nodes) { n in nodeCard(n) }
                        }.padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 8)
            }
            .background(p.surface)
            .overlay { if settings.showSnowflakes { SnowfallView().ignoresSafeArea() } }
            .safeAreaInset(edge: .bottom) { dock }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.selectedNodeID)
            .navigationBarHidden(true)
            .sheet(isPresented: $showAdd) { AddProfileSheet(group: group) }
            .sheet(item: $editing) { n in NodeEditView(node: n) }
            .sheet(isPresented: $showLogs) { NavigationStack { LogsView() } }
            .sheet(isPresented: $showAbout) { NavigationStack { AboutView() } }
            .overlay(alignment: .bottom) { if let toast { ToastView(text: toast).padding(.bottom, 12) } }
            .confirmationDialog("Delete profile?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let t = deleteTarget { store.deleteNode(t) }; deleteTarget = nil }
            }
        }
    }

    // MARK: hero

    private var statusText: String {
        switch vpn.state {
        case .connected: return NSLocalizedString("Connected", comment: "")
        case .connecting: return NSLocalizedString("Connecting…", comment: "")
        case .disconnecting: return NSLocalizedString("Disconnecting…", comment: "")
        case .error(let e): return e
        case .disconnected: return NSLocalizedString("Not connected", comment: "")
        }
    }

    private var hero: some View {
        MikuHero(kicker: greeting, title: heroTitle, subtitle: store.selectedNode?.displayName ?? statusText) {
            GlassIconButton(systemImage: "plus") { showAdd = true }
            Menu {
                Button { Task { await runTests() } } label: { Label("Connection test", systemImage: "speedometer") }
                Button { showLogs = true } label: { Label("Logs", systemImage: "doc.text") }
                Button { showAbout = true } label: { Label("About", systemImage: "info.circle") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.white.opacity(0.18), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.24), lineWidth: 1))
            }
        } footer: {
            HStack(spacing: 6) {
                GlassPill(text: statusText, systemImage: vpn.isConnected ? "checkmark.shield.fill" : "shield.slash")
                GlassPill(text: String(format: NSLocalizedString("%d nodes", comment: ""), allNodes.count), systemImage: "bolt.horizontal")
            }.padding(.top, 4).padding(.trailing, 110)
        }
        .character()
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return NSLocalizedString("Good morning...", comment: "")
        case 12..<17: return NSLocalizedString("Good afternoon...", comment: "")
        case 17..<20: return NSLocalizedString("Good evening...", comment: "")
        case 20..<23: return NSLocalizedString("Good night...", comment: "")
        default: return NSLocalizedString("It's time to go to sleep...", comment: "")
        }
    }

    private var heroTitle: String {
        let n = settings.userName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? NSLocalizedString("master", comment: "")
                         : String(format: NSLocalizedString("Hi, %@", comment: ""), n)
    }

    private var connectButton: some View {
        Button {
            if settings.hapticFeedback { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            Task { await vpn.toggle() }
        } label: {
            ZStack {
                Circle().fill(.white).frame(width: 64, height: 64)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                if vpn.isBusy { ProgressView().tint(p.primary) }
                else { Image(systemName: vpn.isConnected ? "stop.fill" : "paperplane.fill")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(p.primary) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vpn.isConnected ? "Stop" : "Connect")
    }

    // MARK: subscription info (traffic / expiry)

    @ViewBuilder private var subInfo: some View {
        if let g = group, g.isSubscription {
            let m = g.metrics()
            if m.hasQuota || m.daysLeft != nil {
                SoftCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            if m.hasQuota {
                                Text(m.total > 0 ? "\(formatBytes(m.used)) / \(formatBytes(m.total))" : formatBytes(m.used))
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(p.onSurface)
                            }
                            Spacer()
                            if let d = m.daysLeft {
                                Text(d < 0 ? NSLocalizedString("Expired", comment: "") : "\(d) d")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(d < 0 ? p.error : d < 7 ? p.warning : p.success)
                            }
                        }
                        if m.hasQuota && m.total > 0 {
                            ProgressView(value: Double(min(max(m.percent, 0), 100)) / 100)
                                .tint(m.percent >= 90 ? p.error : m.percent >= 75 ? p.warning : p.primary)
                        }
                        if let e = m.expireDate {
                            Text(e.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(p.onSurfaceVariant)
                        }
                    }
                }.padding(.horizontal, 16)
            }
        }
    }

    // MARK: bottom dock

    private var dock: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(statusText).font(.subheadline.weight(.semibold)).foregroundStyle(p.onSurface).lineLimit(1)
                if vpn.isConnected {
                    Text("↑ \(formatSpeed(vpn.uploadSpeed))  ↓ \(formatSpeed(vpn.downloadSpeed))")
                        .font(.caption.monospacedDigit()).foregroundStyle(p.onSurfaceVariant)
                } else if let n = store.selectedNode {
                    Text(n.displayName).font(.caption).foregroundStyle(p.onSurfaceVariant).lineLimit(1)
                }
            }
            Spacer()
            Button { Task { await runTests() } } label: {
                Image(systemName: "speedometer").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(p.primary).frame(width: 44, height: 44)
                    .background(p.primaryContainer, in: Circle())
            }.buttonStyle(.plain)
            Button {
                if settings.hapticFeedback { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                Task { await vpn.toggle() }
            } label: {
                ZStack {
                    PulseRing(color: vpn.isConnected ? p.success : p.primary, active: vpn.isConnected || vpn.isBusy).frame(width: 58, height: 58)
                    Circle().fill(vpn.isConnected ? p.error : p.primary).frame(width: 58, height: 58)
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                    if vpn.isBusy { ProgressView().tint(.white) }
                    else { Image(systemName: vpn.isConnected ? "stop.fill" : "paperplane.fill")
                        .font(.system(size: 22, weight: .bold)).foregroundStyle(.white) }
                }
            }.buttonStyle(.plain)
            .accessibilityLabel(vpn.isConnected ? "Stop" : "Connect")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(p.softPanel, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(p.surfaceVariant.opacity(0.5), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.horizontal, 16).padding(.bottom, 6)
    }

    // MARK: groups chips

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.groups) { g in
                    let sel = g.id == group?.id
                    Button { selectedGroupID = g.id } label: {
                        HStack(spacing: 6) {
                            Text(g.name.isEmpty ? NSLocalizedString("Ungrouped", comment: "") : g.name)
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(store.nodes(in: g).count)").font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background((sel ? p.onPrimary : p.primary).opacity(0.18), in: Capsule())
                        }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(sel ? p.primary : p.secondaryContainer.opacity(0.6), in: Capsule())
                            .foregroundStyle(sel ? p.onPrimary : p.onSurface)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 16)
        }
    }

    // MARK: node cards

    private func nodeCard(_ n: ProxyNode) -> some View {
        let selected = store.selectedNodeID == n.id
        return Button {
            Task { await vpn.switchNode(n) }
        } label: {
            SoftCard(selected: selected) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.displayName).font(.body.weight(.semibold)).foregroundStyle(p.onSurface).lineLimit(2)
                        HStack(spacing: 6) {
                            Text(n.typeLabel).font(.caption2.weight(.bold)).foregroundStyle(p.primary)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(p.primary.opacity(0.12), in: Capsule())
                            if settings.alwaysShowAddress {
                                Text(n.displayAddress).font(.caption).foregroundStyle(p.onSurfaceVariant).lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    latencyLabel(n)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(p.primary) }
                    Menu {
                        Button { editing = n } label: { Label("Edit", systemImage: "pencil") }
                        Button { UIPasteboard.general.string = LinkExporter.link(for: n) ?? ""; show(NSLocalizedString("Copied", comment: "")) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                        Button { Task { await testOne(n) } } label: { Label("Test", systemImage: "speedometer") }
                        Button(role: .destructive) { deleteTarget = n } label: { Label("Delete", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundStyle(p.onSurfaceVariant)
                            .frame(width: 32, height: 32)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { editing = n } label: { Label("Edit", systemImage: "pencil") }
            Button { UIPasteboard.general.string = LinkExporter.link(for: n) ?? "" } label: { Label("Copy link", systemImage: "doc.on.doc") }
            Button { Task { await testOne(n) } } label: { Label("Test", systemImage: "speedometer") }
            Button(role: .destructive) { deleteTarget = n } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder private func latencyLabel(_ n: ProxyNode) -> some View {
        if let l = n.latency {
            if l < 0 { Text("Failed").font(.caption.weight(.semibold)).foregroundStyle(p.error) }
            else { Text("\(l) ms").font(.caption.weight(.semibold)).foregroundStyle(l < 300 ? p.success : l < 800 ? p.warning : p.error) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray").font(.system(size: 40)).foregroundStyle(p.primary.opacity(0.6))
            Text(group?.isSubscription == true ? "Not updated yet" : "Empty group").font(.headline).foregroundStyle(p.onSurface)
            Button { showAdd = true } label: { Label("Add profile", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
        }.padding(.vertical, 40)
    }

    // MARK: tests

    private func runTests() async {
        testing = true; defer { testing = false }
        show("Testing…")
        await vpn.testAll(in: nodes)
        show("Done")
    }
    private func testOne(_ n: ProxyNode) async {
        if vpn.isConnected, store.selectedNodeID == n.id, let ms = await vpn.urlTest() {
            store.setLatency(n.id, ms); store.objectWillChange.send(); return
        }
        let ms = await VPNController.tcpPing(host: n.server, port: n.port)
        store.setLatency(n.id, ms ?? -1); store.objectWillChange.send()
    }
    private func show(_ s: String) {
        withAnimation { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { toast = nil } }
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule()).transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

// MARK: - Add profile (popup_profile_add.xml)

struct AddProfileSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let group: ProxyGroup?
    @State private var text = ""
    @State private var message: String?
    @State private var showFile = false
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Import from clipboard / text") {
                    TextEditor(text: $text).frame(minHeight: 120).font(.system(.footnote, design: .monospaced))
                    Button("Paste") { text = UIPasteboard.general.string ?? "" }
                    Button("Import") { importText(text) }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("Create manually") {
                    ForEach(Self.templates, id: \.0) { t in
                        Button { create(t) } label: { Label(t.0, systemImage: t.1) }
                    }
                }
                Section {
                    Button { showScanner = true } label: { Label("Scan QR code", systemImage: "qrcode.viewfinder") }
                    Button { showFile = true } label: { Label("Import from file", systemImage: "doc") }
                }
                if let message { Section { Text(message).font(.footnote) } }
            }
            .navigationTitle("Add profile").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .fileImporter(isPresented: $showFile, allowedContentTypes: [.data, .json, .plainText, .yaml]) { r in
                if case .success(let url) = r {
                    let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    if let t = try? String(contentsOf: url, encoding: .utf8) { importText(t, fileName: url.lastPathComponent) }
                }
            }
            .sheet(isPresented: $showScanner) { QRScannerView { code in showScanner = false; importText(code) } }
        }
        .presentationDetents([.large])
    }

    static let templates: [(String, String, String, [String: Any])] = [
        ("SSH", "terminal", "ssh", ["type": "ssh", "server": "", "server_port": 22, "user": "root", "password": "", "private_key": ""]),
        ("ShadowTLS", "lock.shield", "shadowtls", ["type": "shadowtls", "server": "", "server_port": 443, "version": 3, "password": "",
                                                   "tls": ["enabled": true, "server_name": ""]]),
        ("Proxy chain", "link", "chain", ["type": "chain", "chain": [String]()]),
    ]

    private func create(_ t: (String, String, String, [String: Any])) {
        let g = (group.flatMap { $0.isSubscription ? nil : $0 }) ?? store.groups.first { !$0.isSubscription } ?? store.groups[0]
        let n = ProxyNode(groupID: g.id, name: t.0, type: t.2, server: t.2 == "chain" ? "" : "", port: (t.3["server_port"] as? Int) ?? 0, outbound: t.3)
        store.addNodes([n], to: g)
        message = "\(t.0) created — open it from the list to edit"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() }
    }

    private func importText(_ t: String, fileName: String = "") {
        let g = (group.flatMap { $0.isSubscription ? nil : $0 }) ?? store.groups.first { !$0.isSubscription } ?? store.groups[0]
        let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")) && !trimmed.contains("\n") && !trimmed.contains(" ") {
            // a single http(s) URL is a subscription link
            ImportRouter.shared.pendingSubscription = ("", trimmed); dismiss(); return
        }
        guard let nodes = SubscriptionParser.parseRaw(trimmed, groupID: g.id, fileName: fileName), !nodes.isEmpty else {
            message = NSLocalizedString("No proxies found", comment: ""); return
        }
        store.addNodes(nodes, to: g)
        message = "\(nodes.count) imported"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() }
    }
}
