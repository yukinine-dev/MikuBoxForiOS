import SwiftUI

/// Raw editor for a node's sing-box outbound (the Android app has one form per protocol;
/// here the JSON is edited directly, name/server/port are mirrored).
struct NodeEditView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var node: ProxyNode
    @State private var json = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Server Settings") {
                    TextField("Profile name", text: $node.name)
                    LabeledContent("Type", value: node.typeLabel)
                    if node.type != "chain" {
                        TextField("Server", text: $node.server).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Port", value: $node.port, format: .number.grouping(.never)).keyboardType(.numberPad)
                    }
                }
                if node.type == "chain" { chainSection }
                if node.type != "chain", !node.isEndpoint, parsed != nil {
                    Section("Protocol Settings") {
                        if has("uuid") { field("UUID", ["uuid"]) }
                        if has("password") { field("Password", ["password"]) }
                        if has("username") { field("Username", ["username"]) }
                        if has("user") { field("Username", ["user"]) }
                        if has("version") { field("Version", ["version"], number: true) }
                        if has("private_key") { field("Private key", ["private_key"]) }
                        if has("host_key") { field("Host key", ["host_key"]) }
                        if has("method") { field("Method", ["method"]) }
                        if has("flow") { field("Flow", ["flow"]) }
                        if has("security") { field("Security", ["security"]) }
                        if has("alter_id") { field("Alter ID", ["alter_id"], number: true) }
                        if has("up_mbps") { field("Up (Mbps)", ["up_mbps"], number: true) }
                        if has("down_mbps") { field("Down (Mbps)", ["down_mbps"], number: true) }
                        if has("obfs") || has("hysteria2") { field("Obfs password", ["obfs", "password"]) }
                    }
                    if has("tls") {
                        Section("TLS") {
                            toggle("TLS", ["tls", "enabled"])
                            field("SNI", ["tls", "server_name"])
                            toggle("Allow insecure", ["tls", "insecure"])
                            field("Reality public key", ["tls", "reality", "public_key"])
                            field("Reality short id", ["tls", "reality", "short_id"])
                            field("uTLS fingerprint", ["tls", "utls", "fingerprint"])
                        }
                    }
                    if has("transport") {
                        Section("Transport") {
                            field("Type", ["transport", "type"])
                            field("Path", ["transport", "path"])
                            field("Host", ["transport", "headers", "Host"])
                            field("Service name", ["transport", "service_name"])
                        }
                    }
                }
                if node.type != "chain" { Section("Outbound JSON") {
                    TextEditor(text: $json).frame(minHeight: 260).font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } }
                if let error { Section { Text(error).foregroundStyle(.red) } }
            }
            .navigationTitle("Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear { json = jsonString(node.outbound) }
        }
    }

    // MARK: chain editor

    private var chainIDs: [String] { (value(["chain"]) as? [String]) ?? [] }

    @ViewBuilder private var chainSection: some View {
        Section {
            ForEach(chainIDs, id: \.self) { id in
                if let n = store.nodes.first(where: { $0.id.uuidString == id }) {
                    HStack { Text(n.displayName); Spacer(); Text(n.typeLabel).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .onMove { from, to in var a = chainIDs; a.move(fromOffsets: from, toOffset: to); setValue(["chain"], a) }
            .onDelete { idx in var a = chainIDs; a.remove(atOffsets: idx); setValue(["chain"], a) }
            Menu {
                ForEach(store.nodes.filter { $0.type != "chain" && !chainIDs.contains($0.id.uuidString) }.prefix(300)) { n in
                    Button("\(n.displayName) · \(n.typeLabel)") { setValue(["chain"], chainIDs + [n.id.uuidString]) }
                }
            } label: { Label("Add proxy to chain", systemImage: "plus") }
        } header: { Text("Proxy chain") } footer: {
            Text("Order: entry (first hop) → exit (last hop). Traffic goes through each proxy in turn.")
        }
        .environment(\.editMode, .constant(.active))
    }

    // MARK: structured fields (edit the JSON text through key paths)

    private var parsed: [String: Any]? {
        guard let d = json.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
    private func has(_ key: String) -> Bool { parsed?[key] != nil }

    private func value(_ path: [String]) -> Any? {
        var cur: Any? = parsed
        for k in path { cur = (cur as? [String: Any])?[k] }
        return cur
    }
    private func setValue(_ path: [String], _ v: Any?) {
        guard var root = parsed else { return }
        func put(_ d: inout [String: Any], _ p: ArraySlice<String>) {
            guard let k = p.first else { return }
            if p.count == 1 { if let v { d[k] = v } else { d.removeValue(forKey: k) }; return }
            var child = d[k] as? [String: Any] ?? [:]
            put(&child, p.dropFirst())
            d[k] = child.isEmpty ? nil : child
        }
        put(&root, path[...])
        if let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
            json = String(decoding: data, as: UTF8.self)
        }
    }
    private func field(_ title: String, _ path: [String], number: Bool = false) -> some View {
        let b = Binding<String>(
            get: { value(path).map { "\($0)" } ?? "" },
            set: { t in
                if t.isEmpty { setValue(path, nil) }
                else if number, let n = Int(t) { setValue(path, n) }
                else if !number { setValue(path, t) }
            })
        return LabeledContent(title) {
            TextField(title, text: b).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .keyboardType(number ? .numberPad : .default)
        }
    }
    private func toggle(_ title: String, _ path: [String]) -> some View {
        Toggle(title, isOn: Binding(get: { (value(path) as? Bool) ?? false }, set: { setValue(path, $0) }))
    }

    private func save() {
        guard let d = json.data(using: .utf8), var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            error = "Invalid JSON"; return
        }
        o["server"] = node.server
        if o["server_port"] != nil || !node.isEndpoint { o["server_port"] = node.port }
        let nd = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? d
        node.outboundJSON = String(decoding: nd, as: UTF8.self)
        store.updateNode(node)
        dismiss()
    }
}
