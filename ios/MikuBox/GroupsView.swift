import SwiftUI

/// GroupScreen.kt: subscription cards with traffic bar, days left, health pill, sync time.
struct GroupsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updater: SubscriptionUpdater
    @EnvironmentObject var vpn: VPNController
    @Environment(\.miku) private var p

    @State private var editing: ProxyGroup?
    @State private var creating = false
    @State private var confirmUpdateAll = false
    @State private var deleteTarget: ProxyGroup?
    @State private var clearTarget: ProxyGroup?
    @State private var result: String?

    private var subs: [ProxyGroup] { store.groups.filter(\.isSubscription) }
    private var nodeCount: Int { store.nodes.count }
    private var attention: Int { store.groups.filter { $0.metrics().health == .warn || $0.metrics().health == .err }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    MikuHero(kicker: "Subscriptions", title: "Group",
                             subtitle: String(format: NSLocalizedString("%d subscriptions", comment: ""), subs.count)) {
                        GlassIconButton(systemImage: "arrow.triangle.2.circlepath") { confirmUpdateAll = true }
                        GlassIconButton(systemImage: "plus") { creating = true }
                    } footer: {
                        HStack(spacing: 8) {
                            GlassPill(text: String(format: NSLocalizedString("%d subscriptions", comment: ""), subs.count))
                            GlassPill(text: String(format: NSLocalizedString("%d nodes", comment: ""), nodeCount))
                            if attention > 0 {
                                GlassPill(text: String(format: NSLocalizedString("%d need attention", comment: ""), attention),
                                          systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                    }
                    ForEach(store.groups) { g in
                        GroupCard(group: g,
                                  count: store.nodes.filter { $0.groupID == g.id }.count,
                                  updating: updater.updating.contains(g.id),
                                  onUpdate: { Task { await update(g) } },
                                  onEdit: { editing = g })
                        .contextMenu {
                            if g.isSubscription {
                                Button { UIPasteboard.general.string = g.subscription?.link } label: { Label("Copy link", systemImage: "link") }
                            }
                            Button { clearTarget = g } label: { Label("Clear profiles", systemImage: "trash.slash") }
                            if store.groups.count > 1 {
                                Button(role: .destructive) { deleteTarget = g } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                }.padding(.vertical, 8)
            }
            .refreshable { await updater.updateAll(byUser: true) }
            .background(p.surface)
            .navigationBarHidden(true)
            .sheet(isPresented: $creating) { GroupEditView(group: nil) }
            .sheet(item: $editing) { g in GroupEditView(group: g) }
            .confirmationDialog("Update all subscriptions?", isPresented: $confirmUpdateAll, titleVisibility: .visible) {
                Button("Yes") { Task { await updater.updateAll(byUser: true) } }
            }
            .confirmationDialog("Clear profiles?", isPresented: Binding(get: { clearTarget != nil }, set: { if !$0 { clearTarget = nil } }), titleVisibility: .visible) {
                Button("Clear profiles", role: .destructive) { if let t = clearTarget { store.clearNodes(of: t) } }
            }
            .confirmationDialog("Are you sure you want to remove this group?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let t = deleteTarget { store.deleteGroup(t) } }
            }
            .alert(result ?? "", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func update(_ g: ProxyGroup) async {
        if let sub = g.subscription, sub.updateWhenConnectedOnly, !vpn.isConnected {
            result = NSLocalizedString("Connect to the proxy first: this subscription updates only when connected.", comment: ""); return
        }
        do {
            let r = try await updater.update(g.id)
            result = r.changed == 0
                ? "\(g.name): " + NSLocalizedString("No difference", comment: "")
                : "\(g.name): " + String(format: NSLocalizedString("Updated %d proxies", comment: ""), r.changed)
        } catch { result = error.localizedDescription }
    }
}

struct GroupCard: View {
    @Environment(\.miku) private var p
    let group: ProxyGroup
    let count: Int
    let updating: Bool
    let onUpdate: () -> Void
    let onEdit: () -> Void

    var body: some View {
        let m = group.metrics()
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.name.isEmpty ? "Ungrouped" : group.name).font(.headline).foregroundStyle(p.onSurface)
                        Text(statusLine).font(.caption).foregroundStyle(p.onSurfaceVariant)
                    }
                    Spacer()
                    healthPill(m)
                }
                if group.isSubscription, m.hasQuota {
                    VStack(alignment: .leading, spacing: 6) {
                        if m.total > 0 {
                            ProgressView(value: Double(m.percent), total: 100).tint(color(m.health))
                        }
                        HStack {
                            Text(String(format: NSLocalizedString("%@ Used", comment: ""), formatBytes(m.used)))
                            if m.total > 0 { Text("/ " + formatBytes(m.total)) }
                            Spacer()
                            if let d = m.daysLeft {
                                Text(d <= 0 ? NSLocalizedString("Expired", comment: "")
                                     : String(format: NSLocalizedString("%d d left", comment: ""), d))
                                    .foregroundStyle(color(m.health))
                            }
                        }.font(.caption.weight(.medium)).foregroundStyle(p.onSurfaceVariant)
                        if let e = m.expireDate {
                            Text(String(format: NSLocalizedString("Expire: %@", comment: ""), e.formatted(date: .abbreviated, time: .omitted)))
                                .font(.caption2).foregroundStyle(p.onSurfaceVariant)
                        }
                    }
                } else if group.isSubscription, let d = m.daysLeft {
                    Text(d <= 0 ? NSLocalizedString("Expired", comment: "") : String(format: NSLocalizedString("%d d left", comment: ""), d))
                        .font(.caption.weight(.semibold)).foregroundStyle(color(m.health))
                }
                HStack(spacing: 8) {
                    if group.isSubscription {
                        Button(action: onUpdate) {
                            HStack(spacing: 6) {
                                if updating { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                                Text("Update")
                            }.font(.subheadline.weight(.semibold))
                        }.buttonStyle(.borderedProminent).disabled(updating)
                    }
                    Button(action: onEdit) { Image(systemName: "pencil") }.buttonStyle(.bordered)
                    Spacer()
                    if let a = group.subscription, a.autoUpdate {
                        Label(intervalText(a.autoUpdateDelay), systemImage: "clock.arrow.circlepath")
                            .font(.caption2).foregroundStyle(p.onSurfaceVariant)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var statusLine: String {
        let nodes = String(format: NSLocalizedString("%d nodes", comment: ""), count)
        guard group.isSubscription, let s = group.subscription else {
            return count == 0 ? NSLocalizedString("Empty group", comment: "") : nodes + " · " + NSLocalizedString("Local group", comment: "")
        }
        if s.lastUpdated <= 0 { return NSLocalizedString("Not updated yet", comment: "") }
        return nodes + " · " + syncedText(s.lastUpdated)
    }

    private func syncedText(_ ts: Int) -> String {
        let diff = max(Int(Date().timeIntervalSince1970) - ts, 0) / 60
        if diff < 2 { return NSLocalizedString("Synced just now", comment: "") }
        if diff < 60 { return String(format: NSLocalizedString("Synced %d min ago", comment: ""), diff) }
        if diff < 1440 { return String(format: NSLocalizedString("Synced %d h ago", comment: ""), diff / 60) }
        return String(format: NSLocalizedString("Synced %d d ago", comment: ""), diff / 1440)
    }

    private func intervalText(_ minutes: Int) -> String {
        minutes % 1440 == 0 ? "\(minutes / 1440)d" : minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes)m"
    }

    private func color(_ h: SubHealth) -> Color {
        switch h { case .ok, .local: return p.success; case .warn: return p.warning; case .err: return p.error }
    }

    @ViewBuilder private func healthPill(_ m: SubMetrics) -> some View {
        if group.isSubscription {
            HStack(spacing: 5) {
                Circle().fill(color(m.health)).frame(width: 7, height: 7)
                Text(m.health == .err ? "Attention" : m.health == .warn ? "Low" : "Active").font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color(m.health).opacity(0.14), in: Capsule())
            .foregroundStyle(color(m.health))
        }
    }
}

/// GroupSettingsActivity: create / edit a group or subscription.
struct GroupEditView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updater: SubscriptionUpdater
    @Environment(\.dismiss) private var dismiss

    let group: ProxyGroup?
    var presetName: String = ""
    var presetLink: String = ""

    @State private var name = ""
    @State private var type: GroupType = .subscription
    @State private var sub = SubscriptionConfig()
    @State private var order: GroupOrder = .origin
    @State private var isSelector = false
    @State private var error: String?
    @State private var busy = false
    @State private var delayText = "1440"

    static let uaPresets: [(String, String)] = [
        ("Default (MikuBox)", ""),
        ("Happ", "Happ/2.7.0"),
        ("v2rayN", "v2rayN/7.0"),
        ("sing-box", "sing-box 1.12.0"),
        ("Clash.Meta", "clash.meta"),
        ("Hiddify", "HiddifyNext/2.0.5"),
        ("Streisand", "Streisand"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Group Settings") {
                    TextField("Group name", text: $name)
                    if group == nil {
                        Picker("Group Type", selection: $type) {
                            Text("Basic").tag(GroupType.basic)
                            Text("Subscription").tag(GroupType.subscription)
                        }.pickerStyle(.segmented)
                    }
                    Picker("Order", selection: $order) {
                        Text("Origin").tag(GroupOrder.origin)
                        Text("By Name").tag(GroupOrder.byName)
                        Text("By Delay").tag(GroupOrder.byDelay)
                    }
                    Toggle("Selector (switch node in core)", isOn: $isSelector)
                }
                if type == .subscription {
                    Section("Subscription Settings") {
                        TextField("Subscription Link", text: $sub.link, axis: .vertical)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        TextField("UserAgent", text: $sub.customUserAgent)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Menu("User-Agent presets") {
                            ForEach(Self.uaPresets, id: \.0) { p in
                                Button(p.0) { sub.customUserAgent = p.1 }
                            }
                        }
                        Toggle("Send device info (HWID)", isOn: $sub.sendHWID)
                        Toggle("Deduplication", isOn: $sub.deduplication)
                        Toggle("Update when connected only", isOn: $sub.updateWhenConnectedOnly)
                    }
                    Section {
                        Toggle("Auto update", isOn: $sub.autoUpdate)
                        if sub.autoUpdate {
                            Picker("Interval", selection: $sub.autoUpdateDelay) {
                                ForEach([15, 30, 60, 180, 360, 720, 1440, 2880, 4320, 10080], id: \.self) { m in
                                    Text(label(m)).tag(m)
                                }
                                if ![15, 30, 60, 180, 360, 720, 1440, 2880, 4320, 10080].contains(sub.autoUpdateDelay) {
                                    Text(label(sub.autoUpdateDelay)).tag(sub.autoUpdateDelay)
                                }
                            }
                        }
                    } header: { Text("Subscription Update") } footer: {
                        Text("iOS decides when background refresh actually runs; due subscriptions are always refreshed when you open the app. Providers that send Profile-Update-Interval set this automatically.")
                    }
                    if sub.lastUpdated > 0 {
                        Section("Info") {
                            if !sub.subscriptionUserinfo.isEmpty { Text(sub.subscriptionUserinfo).font(.caption.monospaced()) }
                            Button("Clear subscription info", role: .destructive) { sub.subscriptionUserinfo = "" }
                        }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .navigationTitle(group == nil ? "Create group" : "Edit group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: { if busy { ProgressView() } else { Text("Save") } }.disabled(busy)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func label(_ m: Int) -> String {
        m < 60 ? "\(m) min" : m < 1440 ? "\(m / 60) h" : "\(m / 1440) d"
    }

    private func load() {
        if let g = group {
            name = g.name; type = g.type; sub = g.subscription ?? SubscriptionConfig()
            order = g.order; isSelector = g.isSelector
        } else {
            name = presetName
            if !presetLink.isEmpty { sub.link = presetLink; type = .subscription }
        }
    }

    private func save() async {
        error = nil
        if type == .subscription {
            let l = sub.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard l.hasPrefix("http://") || l.hasPrefix("https://") || l.hasPrefix("file://") else {
                error = NSLocalizedString("Invalid subscription link", comment: ""); return
            }
            sub.link = l
        }
        var g = group ?? ProxyGroup(name: name)
        let isNew = group == nil
        g.name = name.isEmpty ? (type == .subscription ? "Subscription #\(store.groups.count)" : "Group #\(store.groups.count)") : name
        g.type = type
        g.order = order
        g.isSelector = isSelector
        g.subscription = type == .subscription ? sub : nil
        if isNew { store.addGroup(g) } else { store.updateGroup(g) }
        if type == .subscription && (isNew || group?.subscription?.link != sub.link) {
            busy = true
            do { _ = try await updater.update(g.id) } catch { self.error = error.localizedDescription; busy = false; return }
            busy = false
        }
        dismiss()
    }
}
