import Foundation
import NetworkExtension
import Combine
import Network

enum VPNState: Equatable { case disconnected, connecting, connected, disconnecting, error(String) }

/// iOS replacement for SagerConnection + DataStore.serviceState.
@MainActor
final class VPNController: ObservableObject {
    static let shared = VPNController()

    @Published private(set) var state: VPNState = .disconnected
    @Published private(set) var uploadSpeed: Int64 = 0
    @Published private(set) var downloadSpeed: Int64 = 0
    @Published private(set) var uploadTotal: Int64 = 0
    @Published private(set) var downloadTotal: Int64 = 0
    @Published var lastError: String?

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var statsTask: Task<Void, Never>?
    private let store = Store.shared
    private let settings = AppSettings.shared

    var isConnected: Bool { state == .connected }
    var isBusy: Bool { state == .connecting || state == .disconnecting }

    init() { Task { await loadManager() } }

    // MARK: Manager

    private func loadManager() async {
        do {
            let all = try await NETunnelProviderManager.loadAllFromPreferences()
            manager = all.first ?? NETunnelProviderManager()
            observe()
            apply(manager?.connection.status ?? .invalid)
        } catch { lastError = error.localizedDescription }
    }

    private func configureManager(config: String) async throws -> NETunnelProviderManager {
        let m = manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppGroup.tunnelBundleId
        proto.serverAddress = "MikuBox"
        // Passed inline: the App Group may not be shared when the app is re-signed with a free account.
        proto.providerConfiguration = ["config": config]
        proto.disconnectOnSleep = false
        m.protocolConfiguration = proto
        m.localizedDescription = "MikuBox"
        m.isEnabled = true
        try await m.saveToPreferences()
        try await m.loadFromPreferences()
        manager = m
        observe()
        return m
    }

    private func observe() {
        if let o = statusObserver { NotificationCenter.default.removeObserver(o) }
        guard let c = manager?.connection else { return }
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: c, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.apply(c.status) }
        }
    }

    private func apply(_ s: NEVPNStatus) {
        switch s {
        case .connected: state = .connected; startStats()
        case .connecting, .reasserting: state = .connecting
        case .disconnecting: state = .disconnecting; stopStats()
        case .disconnected, .invalid:
            if case .error = state, s == .disconnected { /* keep error until next attempt */ } else { state = .disconnected }
            stopStats()
            manager?.connection.fetchLastDisconnectError { [weak self] err in
                if let err { Task { @MainActor in self?.state = .error(err.localizedDescription) } }
            }
        @unknown default: state = .disconnected
        }
    }

    // MARK: Control

    func toggle() async { if isConnected || state == .connecting { stop() } else { await start() } }

    func start() async {
        lastError = nil
        guard let node = store.selectedNode ?? store.nodes.first else {
            lastError = NSLocalizedString("No profile selected", comment: ""); return
        }
        store.selectedNodeID = node.id
        do {
            let cfg = try writeConfig(for: node)
            let m = try await configureManager(config: cfg)
            state = .connecting
            try m.connection.startVPNTunnel()
        } catch {
            state = .error(error.localizedDescription)
            lastError = error.localizedDescription
        }
    }

    func stop() { manager?.connection.stopVPNTunnel() }

    /// Called when the user picks another node while connected.
    func switchNode(_ node: ProxyNode) async {
        store.selectedNodeID = node.id
        guard isConnected else { return }
        do {
            let cfg = try writeConfig(for: node)
            if let s = manager?.connection as? NETunnelProviderSession {
                try s.sendProviderMessage(Data(("reload\n" + cfg).utf8)) { _ in }
            }
        } catch { lastError = error.localizedDescription }
    }

    @discardableResult
    func writeConfig(for node: ProxyNode) throws -> String {
        let group = store.groups.first { $0.id == node.groupID }
        let cfg = try ConfigBuilder.build(node: node, group: group,
                                          groupNodes: group.map { store.nodes(in: $0) } ?? [node], allNodes: store.nodes,
                                          rules: store.rules, settings: settings)
        try? cfg.write(to: AppGroup.containerURL.appendingPathComponent("running-config.json"),
                       atomically: true, encoding: .utf8)
        return cfg
    }

    // MARK: Stats (Clash API exposed by the running core)

    private func startStats() {
        stopStats()
        statsTask = Task { [weak self] in
            var lastUp: Int64 = 0, lastDown: Int64 = 0
            while !Task.isCancelled {
                if let (u, d) = await Self.fetchTotals() {
                    await MainActor.run {
                        guard let self else { return }
                        self.uploadSpeed = lastUp == 0 ? 0 : max(u - lastUp, 0)
                        self.downloadSpeed = lastDown == 0 ? 0 : max(d - lastDown, 0)
                        self.uploadTotal = u; self.downloadTotal = d
                    }
                    lastUp = u; lastDown = d
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
    private func stopStats() {
        statsTask?.cancel(); statsTask = nil
        uploadSpeed = 0; downloadSpeed = 0; uploadTotal = 0; downloadTotal = 0
    }

    nonisolated static func fetchTotals() async -> (Int64, Int64)? {
        guard let url = URL(string: "http://127.0.0.1:9090/connections") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let u = (o["uploadTotal"] as? NSNumber)?.int64Value ?? 0
        let d = (o["downloadTotal"] as? NSNumber)?.int64Value ?? 0
        return (u, d)
    }

    // MARK: Latency tests (port of ConnectionTest)

    /// URL test through the running proxy via Clash API (only when connected).
    func urlTest() async -> Int? {
        let urlStr = settings.connectionTestURL
        var c = URLComponents(string: "http://127.0.0.1:9090/proxies/proxy/delay")!
        c.queryItems = [URLQueryItem(name: "url", value: urlStr), URLQueryItem(name: "timeout", value: "5000")]
        guard let u = c.url, let (data, _) = try? await URLSession.shared.data(from: u),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let delay = o["delay"] as? Int else { return nil }
        return delay
    }

    /// TCPing for TCP based protocols; QUIC/UDP based ones can't be measured this way.
    nonisolated static func tcpPing(host: String, port: Int, timeout: TimeInterval = 4) async -> Int? {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return nil }
        return await withCheckedContinuation { cont in
            let conn = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
            let start = Date()
            var done = false
            let finish: (Int?) -> Void = { v in
                if done { return }; done = true; conn.cancel(); cont.resume(returning: v)
            }
            conn.stateUpdateHandler = { st in
                switch st {
                case .ready: finish(Int(Date().timeIntervalSince(start) * 1000))
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }

    func testAll(in nodes: [ProxyNode]) async {
        let udpBased: Set<String> = ["hysteria", "hysteria2", "tuic", "wireguard"]
        await withTaskGroup(of: (UUID, Int?).self) { group in
            var running = 0
            for n in nodes {
                if udpBased.contains(n.type) { continue }
                if running >= 10 { _ = await group.next(); running -= 1 }
                running += 1
                group.addTask { (n.id, await Self.tcpPing(host: n.server, port: n.port)) }
            }
            for await (id, ms) in group {
                store.setLatency(id, ms ?? -1)
                store.objectWillChange.send()
            }
        }
        store.save()
    }
}
