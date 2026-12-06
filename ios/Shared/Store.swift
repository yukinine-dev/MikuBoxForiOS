import Foundation
import Combine

/// Persistent data (groups, nodes, rules, selected node) in the App Group container
/// so the Packet Tunnel extension can read it. Replaces Room (SagerDatabase).
final class Store: ObservableObject {
    static let shared = Store()

    @Published var groups: [ProxyGroup] = []
    @Published var nodes: [ProxyNode] = []
    @Published var rules: [RouteRule] = []
    @Published var selectedNodeID: UUID? { didSet { save() } }

    private struct Snapshot: Codable {
        var groups: [ProxyGroup]
        var nodes: [ProxyNode]
        var rules: [RouteRule]
        var selectedNodeID: UUID?
    }

    private let url = AppGroup.containerURL.appendingPathComponent("mikubox-db.json")
    private var loading = false

    init() { load() }

    func load() {
        loading = true
        defer { loading = false }
        if let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Snapshot.self, from: d) {
            groups = s.groups; nodes = s.nodes; rules = s.rules; selectedNodeID = s.selectedNodeID
        }
        if groups.isEmpty {
            // "Ungrouped" default group, like Android's group_default
            groups = [ProxyGroup(name: "Ungrouped")]
            save()
        }
    }

    func save() {
        guard !loading else { return }
        let snap = Snapshot(groups: groups, nodes: nodes, rules: rules, selectedNodeID: selectedNodeID)
        if let d = try? JSONEncoder().encode(snap) { try? d.write(to: url, options: .atomic) }
    }

    // MARK: Queries

    func nodes(in group: ProxyGroup) -> [ProxyNode] {
        let list = nodes.filter { $0.groupID == group.id }
        switch group.order {
        case .origin: return list.sorted { $0.userOrder < $1.userOrder }
        case .byName: return list.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .byDelay:
            func key(_ n: ProxyNode) -> Int { guard let l = n.latency, l >= 0 else { return Int.max }; return l }
            return list.sorted { key($0) < key($1) }
        }
    }

    var selectedNode: ProxyNode? { nodes.first { $0.id == selectedNodeID } }

    // MARK: Mutations

    func addGroup(_ g: ProxyGroup) { var g = g; g.userOrder = (groups.map(\.userOrder).max() ?? 0) + 1; groups.append(g); save() }
    func updateGroup(_ g: ProxyGroup) { if let i = groups.firstIndex(where: { $0.id == g.id }) { groups[i] = g; save() } }
    func deleteGroup(_ g: ProxyGroup) {
        let ids = Set(nodes.filter { $0.groupID == g.id }.map(\.id))
        if let s = selectedNodeID, ids.contains(s) { selectedNodeID = nil }
        nodes.removeAll { $0.groupID == g.id }
        groups.removeAll { $0.id == g.id }
        save()
    }
    func clearNodes(of g: ProxyGroup) {
        nodes.removeAll { $0.groupID == g.id }
        save()
    }
    func addNodes(_ n: [ProxyNode], to g: ProxyGroup) {
        var order = (nodes.filter { $0.groupID == g.id }.map(\.userOrder).max() ?? 0)
        for var node in n { order += 1; node.groupID = g.id; node.userOrder = order; nodes.append(node) }
        save()
    }
    func deleteNode(_ n: ProxyNode) {
        nodes.removeAll { $0.id == n.id }
        if selectedNodeID == n.id { selectedNodeID = nil }
        save()
    }
    func updateNode(_ n: ProxyNode) { if let i = nodes.firstIndex(where: { $0.id == n.id }) { nodes[i] = n; save() } }
    func setLatency(_ id: UUID, _ ms: Int?) { if let i = nodes.firstIndex(where: { $0.id == id }) { nodes[i].latency = ms } }

    func addRule(_ r: RouteRule) { var r = r; r.userOrder = (rules.map(\.userOrder).max() ?? 0) + 1; rules.append(r); save() }
    func updateRule(_ r: RouteRule) { if let i = rules.firstIndex(where: { $0.id == r.id }) { rules[i] = r; save() } }
    func deleteRule(_ r: RouteRule) { rules.removeAll { $0.id == r.id }; save() }
}
