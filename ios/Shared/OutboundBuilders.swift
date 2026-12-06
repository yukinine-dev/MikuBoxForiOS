import Foundation

/// Port of StandardV2RayBean + buildSingBoxOutbound*. Every parser (URI, Clash YAML)
/// fills one of these and calls `outbound()`.
struct V2Bean {
    enum Kind { case vmess, vless, trojan, http }
    var kind: Kind
    var name = ""
    var server = ""
    var port = 443
    var uuid = ""            // uuid, or password for trojan
    var username = ""        // http
    var password = ""        // http
    var alterId = 0
    var encryption = ""      // vmess cipher / vless flow
    var packetEncoding = 0   // 0 none, 1 packetaddr, 2 xudp
    var type = "tcp"         // tcp ws http grpc httpupgrade quic
    var host = ""
    var path = ""
    var wsMaxEarlyData = 0
    var earlyDataHeaderName = ""
    var security = ""        // "tls" or ""
    var sni = ""
    var alpn = ""
    var allowInsecure = false
    var utlsFingerprint = ""
    var realityPubKey = ""
    var realityShortId = ""
    var certificates = ""
    var enableECH = false
    var echConfig = ""
    var enableMux = false
    var muxConcurrency = 0
    var muxPadding = false

    var isTLS: Bool { security == "tls" }

    func tls(globalInsecure: Bool = false) -> [String: Any]? {
        guard isTLS else { return nil }
        var t: [String: Any] = ["enabled": true]
        if allowInsecure || globalInsecure { t["insecure"] = true }
        if !sni.isEmpty { t["server_name"] = sni }
        if !alpn.isEmpty { t["alpn"] = alpn.listByLineOrComma() }
        if !certificates.isEmpty { t["certificate"] = certificates }
        var fp = utlsFingerprint
        if !realityPubKey.isEmpty {
            t["reality"] = ["enabled": true, "public_key": realityPubKey, "short_id": realityShortId]
            if fp.isEmpty { fp = "chrome" }
        }
        if !fp.isEmpty { t["utls"] = ["enabled": true, "fingerprint": fp] }
        if enableECH {
            var e: [String: Any] = ["enabled": true]
            if !echConfig.isEmpty { e["config"] = echConfig.components(separatedBy: "\n") }
            t["ech"] = e
        }
        return t
    }

    func transport() -> [String: Any]? {
        switch type {
        case "ws":
            var o: [String: Any] = ["type": "ws"]
            if !host.isEmpty { o["headers"] = ["Host": host] }
            var p = path
            if p.contains("?ed=") {
                o["max_early_data"] = Int(p.components(separatedBy: "?ed=").last ?? "") ?? 2048
                o["early_data_header_name"] = "Sec-WebSocket-Protocol"
                p = p.components(separatedBy: "?ed=").first ?? p
            }
            o["path"] = p.isEmpty ? "/" : p
            if wsMaxEarlyData > 0 { o["max_early_data"] = wsMaxEarlyData }
            if !earlyDataHeaderName.isEmpty { o["early_data_header_name"] = earlyDataHeaderName }
            return o
        case "http":
            var o: [String: Any] = ["type": "http"]
            if !isTLS { o["method"] = "GET" }
            if !host.isEmpty { o["host"] = host.components(separatedBy: ",") }
            o["path"] = path.isEmpty ? "/" : path
            return o
        case "quic": return ["type": "quic"]
        case "grpc": return ["type": "grpc", "service_name": path]
        case "httpupgrade": return ["type": "httpupgrade", "host": host, "path": path]
        default: return nil
        }
    }

    func outbound(globalInsecure: Bool = false) -> [String: Any] {
        var o: [String: Any] = ["server": server, "server_port": port]
        func pe() {
            switch packetEncoding {
            case 1: o["packet_encoding"] = "packetaddr"
            case 2: o["packet_encoding"] = "xudp"
            default: break
            }
        }
        switch kind {
        case .http:
            o["type"] = "http"
            if !username.isEmpty { o["username"] = username }
            if !password.isEmpty { o["password"] = password }
            if let t = tls(globalInsecure: globalInsecure) { o["tls"] = t }
        case .vless:
            o["type"] = "vless"
            o["uuid"] = uuid
            if !encryption.isEmpty && encryption != "auto" { o["flow"] = encryption }
            pe()
            if let t = tls(globalInsecure: globalInsecure) { o["tls"] = t }
            if let tr = transport() { o["transport"] = tr }
        case .vmess:
            o["type"] = "vmess"
            o["uuid"] = uuid
            o["alter_id"] = alterId
            o["security"] = encryption.isEmpty ? "auto" : encryption
            pe()
            if let t = tls(globalInsecure: globalInsecure) { o["tls"] = t }
            if let tr = transport() { o["transport"] = tr }
        case .trojan:
            o["type"] = "trojan"
            o["password"] = uuid
            if let t = tls(globalInsecure: globalInsecure) { o["tls"] = t }
            if let tr = transport() { o["transport"] = tr }
        }
        if enableMux {
            var m: [String: Any] = ["enabled": true, "protocol": "h2mux"]
            if muxConcurrency > 0 { m["max_streams"] = muxConcurrency }
            if muxPadding { m["padding"] = true }
            o["multiplex"] = m
        }
        return o
    }

    func node(groupID: UUID) -> ProxyNode {
        let t: String
        switch kind { case .vmess: t = "vmess"; case .vless: t = "vless"; case .trojan: t = "trojan"; case .http: t = "http" }
        return ProxyNode(groupID: groupID, name: name, type: t, server: server, port: port, outbound: outbound())
    }
}

// MARK: - Hysteria / TUIC / etc. builders

func hopPorts(_ s: String) -> [String] {
    s.listByLineOrComma().compactMap { raw -> String? in
        let r = raw.replacingOccurrences(of: "-", with: ":")
        let parts = r.components(separatedBy: ":")
        if parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil { return r }
        if parts.count == 1, Int(parts[0]) != nil { return "\(parts[0]):\(parts[0])" }
        return nil
    }
}

func buildTLS(sni: String = "", alpn: String = "", ca: String = "", insecure: Bool = false,
              fingerprint: String = "", disableSNI: Bool = false) -> [String: Any] {
    var t: [String: Any] = ["enabled": true]
    if !sni.isEmpty { t["server_name"] = sni }
    if !alpn.isEmpty { t["alpn"] = alpn.listByLineOrComma() }
    if !ca.isEmpty { t["certificate"] = ca }
    if insecure { t["insecure"] = true }
    if disableSNI { t["disable_sni"] = true }
    if !fingerprint.isEmpty { t["utls"] = ["enabled": true, "fingerprint": fingerprint] }
    return t
}

func hysteriaOutbound(version: Int, server: String, ports: String, auth: String, authIsBase64: Bool = false,
                      obfs: String, up: Int, down: Int, sni: String, alpn: String, insecure: Bool,
                      hopInterval: Int = 10, disableMtuDiscovery: Bool = false,
                      recvWindow: Int = 0, recvWindowConn: Int = 0) -> [String: Any] {
    var o: [String: Any] = ["server": server]
    if let p = Int(ports) { o["server_port"] = p } else { o["server_ports"] = hopPorts(ports) }
    o["hop_interval"] = "\(hopInterval)s"
    if version == 1 {
        o["type"] = "hysteria"
        o["up_mbps"] = up > 0 ? up : 10
        o["down_mbps"] = down > 0 ? down : 50
        if !obfs.isEmpty { o["obfs"] = obfs }
        if !auth.isEmpty { o[authIsBase64 ? "auth" : "auth_str"] = auth }
        if disableMtuDiscovery { o["disable_mtu_discovery"] = true }
        if recvWindow > 0 { o["recv_window"] = recvWindow }
        if recvWindowConn > 0 { o["recv_window_conn"] = recvWindowConn }
        o["tls"] = buildTLS(sni: sni, alpn: alpn, insecure: insecure)
    } else {
        o["type"] = "hysteria2"
        if up > 0 { o["up_mbps"] = up }
        if down > 0 { o["down_mbps"] = down }
        if !obfs.isEmpty { o["obfs"] = ["type": "salamander", "password": obfs] }
        o["password"] = auth
        o["tls"] = buildTLS(sni: sni, alpn: alpn.isEmpty ? "h3" : alpn, insecure: insecure)
    }
    return o
}

func tuicOutbound(server: String, port: Int, uuid: String, password: String, congestion: String,
                  udpRelay: String, sni: String, alpn: String, insecure: Bool, disableSNI: Bool,
                  reduceRTT: Bool) -> [String: Any] {
    var o: [String: Any] = ["type": "tuic", "server": server, "server_port": port,
                            "uuid": uuid, "password": password]
    o["congestion_control"] = congestion.isEmpty ? "cubic" : congestion
    if udpRelay == "quic" { o["udp_relay_mode"] = "quic" }
    if reduceRTT { o["zero_rtt_handshake"] = true }
    o["tls"] = buildTLS(sni: sni, alpn: alpn, insecure: insecure, disableSNI: disableSNI)
    return o
}

func anytlsOutbound(server: String, port: Int, password: String, sni: String, alpn: String,
                    insecure: Bool, fingerprint: String) -> [String: Any] {
    ["type": "anytls", "server": server, "server_port": port, "password": password,
     "tls": buildTLS(sni: sni, alpn: alpn, insecure: insecure, fingerprint: fingerprint)]
}

func shadowsocksOutbound(server: String, port: Int, method: String, password: String, plugin: String) -> [String: Any] {
    var o: [String: Any] = ["type": "shadowsocks", "server": server, "server_port": port,
                            "method": method, "password": password]
    if !plugin.isEmpty {
        let p = plugin.components(separatedBy: ";")
        let name = p[0]
        if name != "none" && !name.isEmpty {
            o["plugin"] = name == "simple-obfs" ? "obfs-local" : name
            o["plugin_opts"] = p.dropFirst().joined(separator: ";")
        }
    }
    return o
}

func parseReserved(_ s: String) -> [Int]? {
    let t = s.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return nil }
    let list = t.listByLineOrComma()
    if list.count == 3 {
        let ints = list.map { Int($0.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "").replacingOccurrences(of: " ", with: "")) }
        if ints.allSatisfy({ $0 != nil }) { return ints.map { $0! & 0xFF } }
    }
    if let d = Data(base64Encoded: t), d.count == 3 { return d.map { Int($0) } }
    return nil
}

func wireguardEndpoint(localAddress: String, privateKey: String, mtu: Int?, server: String, port: Int,
                       peerPublicKey: String, preShared: String?, reserved: String) -> [String: Any] {
    var peer: [String: Any] = ["address": server, "port": port, "public_key": peerPublicKey,
                               "allowed_ips": ["0.0.0.0/0", "::/0"]]
    if let ps = preShared, !ps.isEmpty { peer["pre_shared_key"] = ps }
    if let r = parseReserved(reserved) { peer["reserved"] = r }
    var o: [String: Any] = ["type": "wireguard", "address": localAddress.listByLineOrComma(),
                            "private_key": privateKey, "peers": [peer]]
    if let m = mtu, m > 0 { o["mtu"] = m }
    return o
}
