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
                    TextField("Server", text: $node.server).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Port", value: $node.port, format: .number.grouping(.never)).keyboardType(.numberPad)
                }
                Section("Outbound JSON") {
                    TextEditor(text: $json).frame(minHeight: 260).font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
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
