import SwiftUI
import Network

/// ToolsScreen.kt: network tools (HostToIP, hostname finder, STUN...) + backup.
struct ToolsView: View {
    @Environment(\.miku) private var p
    @EnvironmentObject var store: Store
    @State private var exportURL: URL?
    @State private var showImport = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    MikuHero(kicker: "MikuBox", title: "Tools", subtitle: "Magic box assistance from Miku.") { EmptyView() }
                    SectionHeader(text: "Network").frame(maxWidth: .infinity, alignment: .leading)
                    tool("Host to IP", "Resolve a hostname to its addresses", "network") { HostToIPView() }
                    tool("STUN test", "Detect NAT type and public address", "arrow.left.arrow.right") { StunView() }
                    tool("Host checker", "Check IP / ISP info of the current connection", "location.magnifyingglass") { IPInfoView() }
                    SectionHeader(text: "Backup").frame(maxWidth: .infinity, alignment: .leading)
                    SoftCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Export groups, profiles and rules as one JSON file.").font(.footnote).foregroundStyle(p.onSurfaceVariant)
                            HStack {
                                if let u = exportURL ?? makeBackup() {
                                    ShareLink(item: u) { Label("Export", systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent)
                                }
                                Button { showImport = true } label: { Label("Import", systemImage: "square.and.arrow.down") }.buttonStyle(.bordered)
                            }
                        }
                    }.padding(.horizontal, 16)
                }.padding(.vertical, 8)
            }
            .background(p.surface).navigationBarHidden(true)
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { r in
                if case .success(let url) = r {
                    let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    if let d = try? Data(contentsOf: url) { restore(d) }
                }
            }
        }
    }

    private func tool<D: View>(_ title: String, _ sub: String, _ icon: String, @ViewBuilder dest: () -> D) -> some View {
        NavigationLink { dest() } label: {
            SoftCard {
                HStack(spacing: 14) {
                    Image(systemName: icon).font(.title3).foregroundStyle(p.primary)
                        .frame(width: 44, height: 44).background(p.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading) {
                        Text(title).font(.headline).foregroundStyle(p.onSurface)
                        Text(sub).font(.caption).foregroundStyle(p.onSurfaceVariant)
                    }
                    Spacer(); Image(systemName: "chevron.right").foregroundStyle(p.onSurfaceVariant)
                }
            }
        }.buttonStyle(.plain).padding(.horizontal, 16)
    }

    private struct Backup: Codable { var groups: [ProxyGroup]; var nodes: [ProxyNode]; var rules: [RouteRule] }

    private func makeBackup() -> URL? {
        let b = Backup(groups: store.groups, nodes: store.nodes, rules: store.rules)
        guard let d = try? JSONEncoder().encode(b) else { return nil }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("mikubox-backup.json")
        try? d.write(to: u)
        return u
    }
    private func restore(_ d: Data) {
        guard let b = try? JSONDecoder().decode(Backup.self, from: d) else { return }
        store.groups = b.groups; store.nodes = b.nodes; store.rules = b.rules; store.save()
    }
}

struct HostToIPView: View {
    @Environment(\.miku) private var p
    @State private var host = ""
    @State private var results: [String] = []
    @State private var busy = false
    var body: some View {
        Form {
            TextField("example.com", text: $host).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button { Task { await run() } } label: { busy ? AnyView(ProgressView()) : AnyView(Text("Resolve")) }.disabled(host.isEmpty || busy)
            ForEach(results, id: \.self) { Text($0).font(.system(.body, design: .monospaced)).textSelection(.enabled) }
        }.navigationTitle("Host to IP").navigationBarTitleDisplayMode(.inline)
    }
    private func run() async {
        busy = true; defer { busy = false }
        let h = host.trimmingCharacters(in: .whitespaces)
        results = await Task.detached { () -> [String] in
            var hints = addrinfo(); hints.ai_socktype = SOCK_STREAM
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(h, nil, &hints, &res) == 0, let first = res else { return ["Domain not found"] }
            defer { freeaddrinfo(res) }
            var out: [String] = []
            var cur: UnsafeMutablePointer<addrinfo>? = first
            while let c = cur {
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(c.pointee.ai_addr, c.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let s = String(cString: buf); if !out.contains(s) { out.append(s) }
                }
                cur = c.pointee.ai_next
            }
            return out
        }.value
    }
}

struct IPInfoView: View {
    @State private var text = "…"
    var body: some View {
        ScrollView { Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).padding() }
            .navigationTitle("Host checker").navigationBarTitleDisplayMode(.inline)
            .task {
                if let (d, _) = try? await URLSession.shared.data(from: URL(string: "https://ipinfo.io/json")!),
                   let o = try? JSONSerialization.jsonObject(with: d),
                   let pd = try? JSONSerialization.data(withJSONObject: o, options: .prettyPrinted) {
                    text = String(decoding: pd, as: UTF8.self)
                } else { text = "Failed" }
            }
    }
}

/// STUN binding request (RFC 5389) → mapped address.
struct StunView: View {
    @State private var server = "stun.l.google.com:19302"
    @State private var result = ""
    @State private var busy = false
    var body: some View {
        Form {
            TextField("Server", text: $server).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Test") { Task { await run() } }.disabled(busy)
            if !result.isEmpty { Text(result).font(.system(.footnote, design: .monospaced)).textSelection(.enabled) }
        }.navigationTitle("STUN test").navigationBarTitleDisplayMode(.inline)
    }
    private func run() async {
        busy = true; defer { busy = false }
        let parts = server.split(separator: ":")
        guard let host = parts.first, let port = NWEndpoint.Port(rawValue: UInt16(parts.count > 1 ? String(parts[1]) : "3478") ?? 3478) else { return }
        result = await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
            let c = NWConnection(host: NWEndpoint.Host(String(host)), port: port, using: .udp)
            var done = false
            func finish(_ s: String) { if !done { done = true; c.cancel(); cont.resume(returning: s) } }
            var req = Data([0x00, 0x01, 0x00, 0x00, 0x21, 0x12, 0xA4, 0x42])
            req.append(Data((0..<12).map { _ in UInt8.random(in: 0...255) }))
            c.stateUpdateHandler = { st in
                if case .ready = st {
                    c.send(content: req, completion: .contentProcessed { _ in })
                    c.receiveMessage { data, _, _, _ in
                        guard let d = data, d.count > 20 else { finish("No response"); return }
                        var i = 20
                        while i + 4 <= d.count {
                            let t = (Int(d[i]) << 8) | Int(d[i + 1]), l = (Int(d[i + 2]) << 8) | Int(d[i + 3])
                            if t == 0x0020, l >= 8, i + 4 + l <= d.count, d[i + 5] == 0x01 {
                                let port = ((Int(d[i + 6]) << 8) | Int(d[i + 7])) ^ 0x2112
                                let ip = (0..<4).map { String(d[i + 8 + $0] ^ [0x21, 0x12, 0xA4, 0x42][$0]) }.joined(separator: ".")
                                finish("Mapped address: \(ip):\(port)"); return
                            }
                            i += 4 + l + ((4 - l % 4) % 4)
                        }
                        finish("Unexpected response")
                    }
                } else if case .failed = st { finish("Failed") }
            }
            c.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { finish("Timeout") }
        }
    }
}
