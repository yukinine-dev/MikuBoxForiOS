import Foundation
import Yams

/// Port of RawUpdater.parseRaw: Clash/Meta YAML, WireGuard .conf, sing-box JSON,
/// Hysteria/Shadowsocks JSON, base64 and plain link lists.
enum SubscriptionParser {

    static func parseRaw(_ text: String, groupID: UUID, fileName: String = "") -> [ProxyNode]? {
        if text.contains("proxies:") {
            if let nodes = try? parseClash(text, groupID: groupID), !nodes.isEmpty { return nodes }
        } else if text.contains("[Interface]") {
            if let nodes = try? parseWireGuardConf(text, groupID: groupID, fileName: fileName), !nodes.isEmpty {
                return nodes
            }
        }
        if let data = text.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            let nodes = parseJSON(json, groupID: groupID)
            if !nodes.isEmpty { return nodes }
        }
        if let dec = text.decodeBase64UrlSafe() {
            let nodes = parseLinks(dec, groupID: groupID)
            if !nodes.isEmpty { return nodes }
        }
        let nodes = parseLinks(text, groupID: groupID)
        return nodes.isEmpty ? nil : nodes
    }

    static func parseLinks(_ text: String, groupID: UUID) -> [ProxyNode] {
        text.components(separatedBy: CharacterSet.newlines)
            .flatMap { $0.components(separatedBy: " ") }
            .compactMap { LinkParser.parse($0, groupID: groupID) }
    }

    // MARK: JSON

    static func parseJSON(_ json: Any, groupID: UUID) -> [ProxyNode] {
        if let arr = json as? [Any] {
            return arr.flatMap { parseJSON($0, groupID: groupID) }
        }
        guard let o = json as? [String: Any] else { return [] }

        if o["server"] != nil, o["up"] != nil || o["up_mbps"] != nil, let s = o["server"] as? String {
            // Hysteria 1 client config
            let host = s.components(separatedBy: ":").dropLast().joined(separator: ":").trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let ports = s.components(separatedBy: ":").last ?? "443"
            let auth = (o["auth"] as? String) ?? (o["auth_str"] as? String) ?? ""
            let out = hysteriaOutbound(
                version: 1, server: host, ports: ports, auth: auth, authIsBase64: o["auth"] != nil,
                obfs: (o["obfs"] as? String) ?? "", up: (o["up_mbps"] as? Int) ?? 10,
                down: (o["down_mbps"] as? Int) ?? 50, sni: (o["server_name"] as? String) ?? "",
                alpn: (o["alpn"] as? String) ?? "", insecure: (o["insecure"] as? Bool) ?? false)
            return [ProxyNode(groupID: groupID, name: "", type: "hysteria", server: host,
                              port: Int(ports) ?? 443, outbound: out)]
        }
        if let method = o["method"] as? String, let server = o["server"] as? String {
            let port = (o["server_port"] as? Int) ?? 0
            var plugin = ""
            if let p = o["plugin"] as? String, !p.isEmpty {
                plugin = p + ";" + ((o["plugin_opts"] as? String) ?? "")
            }
            let out = shadowsocksOutbound(server: server, port: port, method: method,
                                          password: (o["password"] as? String) ?? "", plugin: plugin)
            return [ProxyNode(groupID: groupID, name: (o["remarks"] as? String) ?? "", type: "shadowsocks",
                              server: server, port: port, outbound: out)]
        }
        if let outbounds = o["outbounds"] as? [[String: Any]] {
            return outbounds.compactMap { ob in
                guard let ty = ob["type"] as? String, !ty.isEmpty,
                      !["dns", "block", "direct", "selector", "urltest"].contains(ty) else { return nil }
                return nodeFromSingBox(ob, groupID: groupID)
            }
        }
        var eps: [ProxyNode] = []
        if let endpoints = o["endpoints"] as? [[String: Any]] {
            eps = endpoints.compactMap { nodeFromSingBox($0, groupID: groupID) }
        }
        if !eps.isEmpty { return eps }
        if o["server"] != nil, o["server_port"] != nil {
            return [nodeFromSingBox(o, groupID: groupID)].compactMap { $0 }
        }
        return []
    }

    static func nodeFromSingBox(_ ob: [String: Any], groupID: UUID) -> ProxyNode? {
        var o = ob
        let tag = (o.removeValue(forKey: "tag") as? String) ?? ""
        let type = (o["type"] as? String) ?? "custom"
        let server = (o["server"] as? String) ?? ((o["peers"] as? [[String: Any]])?.first?["address"] as? String) ?? ""
        let port = (o["server_port"] as? Int) ?? ((o["peers"] as? [[String: Any]])?.first?["port"] as? Int) ?? 0
        return ProxyNode(groupID: groupID, name: tag, type: type, server: server, port: port,
                         outbound: o, isEndpoint: type == "wireguard")
    }

    // MARK: WireGuard .conf

    static func parseWireGuardConf(_ conf: String, groupID: UUID, fileName: String) throws -> [ProxyNode] {
        var sections: [(String, [String: [String]])] = []
        for raw in conf.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                sections.append((String(line.dropFirst().dropLast()), [:]))
            } else if let eq = line.firstIndex(of: "="), !sections.isEmpty {
                let k = line[..<eq].trimmingCharacters(in: .whitespaces)
                let v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                sections[sections.count - 1].1[k, default: []].append(v)
            }
        }
        guard let iface = sections.first(where: { $0.0.lowercased() == "interface" })?.1 else {
            throw ParseError("Missing 'Interface' selection")
        }
        guard let addrs = iface["Address"], !addrs.isEmpty else { throw ParseError("Empty address") }
        let local = addrs.flatMap { $0.components(separatedBy: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        let priv = iface["PrivateKey"]?.first ?? ""
        let mtu = Int(iface["MTU"]?.first ?? "")
        var nodes: [ProxyNode] = []
        for (n, p) in sections where n.lowercased() == "peer" {
            guard let ep = p["Endpoint"]?.first, ep.contains(":"),
                  let port = Int(ep.components(separatedBy: ":").last ?? ""),
                  let pub = p["PublicKey"]?.first else { continue }
            let host = ep.components(separatedBy: ":").dropLast().joined(separator: ":")
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let o = wireguardEndpoint(localAddress: local, privateKey: priv, mtu: mtu, server: host, port: port,
                                      peerPublicKey: pub, preShared: p["PresharedKey"]?.first, reserved: "")
            nodes.append(ProxyNode(groupID: groupID,
                                   name: fileName.isEmpty ? "" : (fileName as NSString).deletingPathExtension,
                                   type: "wireguard", server: host, port: port, outbound: o, isEndpoint: true))
        }
        if nodes.isEmpty { throw ParseError("Empty available peer list") }
        return nodes
    }

    // MARK: Clash / Clash.Meta

    static func parseClash(_ text: String, groupID: UUID) throws -> [ProxyNode] {
        guard let root = try Yams.load(yaml: text) as? [String: Any],
              let proxies = root["proxies"] as? [[String: Any]] else {
            throw ParseError("no proxies found in file")
        }
        let globalFP = (root["global-client-fingerprint"] as? String) ?? ""
        var out: [ProxyNode] = []

        func s(_ v: Any?) -> String? {
            guard let v = v, !(v is NSNull) else { return nil }
            if let b = v as? Bool { return b ? "true" : "false" }
            return "\(v)"
        }
        func b(_ v: Any?) -> Bool { s(v) == "true" }
        func i(_ v: Any?) -> Int? { s(v).flatMap { Int($0) } }
        func list(_ v: Any?) -> String? { (v as? [Any])?.map { "\($0)" }.joined(separator: "\n") }

        for p in proxies {
            guard let type = p["type"] as? String else { continue }
            let name = s(p["name"]) ?? ""
            switch type {
            case "socks5":
                guard let server = s(p["server"]), let port = i(p["port"]) else { continue }
                var o: [String: Any] = ["type": "socks", "server": server, "server_port": port, "version": "5"]
                if let u = s(p["username"]) { o["username"] = u }
                if let pw = s(p["password"]) { o["password"] = pw }
                out.append(ProxyNode(groupID: groupID, name: name, type: "socks", server: server, port: port, outbound: o))

            case "http":
                var bean = V2Bean(kind: .http)
                guard let server = s(p["server"]), let port = i(p["port"]) else { continue }
                bean.server = server; bean.port = port; bean.name = name
                bean.username = s(p["username"]) ?? ""; bean.password = s(p["password"]) ?? ""
                if b(p["tls"]) { bean.security = "tls" }
                bean.sni = s(p["sni"]) ?? ""
                bean.allowInsecure = b(p["skip-cert-verify"])
                out.append(bean.node(groupID: groupID))

            case "ss":
                guard let server = s(p["server"]), let port = i(p["port"]) else { continue }
                var plugin: [String] = []
                if let pl = s(p["plugin"]), let opts = p["plugin-opts"] as? [String: Any] {
                    if pl == "obfs" {
                        plugin = ["obfs-local", "obfs=" + (s(opts["mode"]) ?? ""), "obfs-host=" + (s(opts["host"]) ?? "")]
                    } else if pl == "v2ray-plugin" {
                        plugin = ["v2ray-plugin", "mode=" + (s(opts["mode"]) ?? "")]
                        if s(opts["tls"]) == "true" { plugin.append("tls") }
                        plugin.append("host=" + (s(opts["host"]) ?? ""))
                        plugin.append("path=" + (s(opts["path"]) ?? ""))
                        if b(opts["mux"]) { plugin.append("mux=8") }
                    }
                }
                var cipher = s(p["cipher"]) ?? ""
                if cipher == "dummy" { cipher = "none" }
                let o = shadowsocksOutbound(server: server, port: port, method: cipher,
                                            password: s(p["password"]) ?? "", plugin: plugin.joined(separator: ";"))
                out.append(ProxyNode(groupID: groupID, name: name, type: "shadowsocks", server: server, port: port, outbound: o))

            case "vmess", "vless", "trojan":
                guard let node = clashV2Ray(p, type: type, groupID: groupID, globalFP: globalFP) else { continue }
                out.append(node)

            case "anytls":
                guard let server = s(p["server"]), let port = i(p["port"]) else { continue }
                let o = anytlsOutbound(server: server, port: port, password: s(p["password"]) ?? "",
                                       sni: s(p["sni"]) ?? "", alpn: list(p["alpn"]) ?? "",
                                       insecure: b(p["skip-cert-verify"]), fingerprint: s(p["client-fingerprint"]) ?? "")
                out.append(ProxyNode(groupID: groupID, name: name, type: "anytls", server: server, port: port, outbound: o))

            case "hysteria", "hysteria2":
                guard let server = s(p["server"]) else { continue }
                var ports = s(p["port"]) ?? "443"
                if let hp = s(p["ports"]), !hp.isEmpty { ports = hp }
                func mbps(_ v: Any?, _ d: Int) -> Int { Int((s(v) ?? "").components(separatedBy: " ").first ?? "") ?? d }
                let v1 = type == "hysteria"
                let o = hysteriaOutbound(
                    version: v1 ? 1 : 2, server: server, ports: ports,
                    auth: v1 ? (s(p["auth-str"]) ?? s(p["auth_str"]) ?? "") : (s(p["password"]) ?? ""),
                    obfs: v1 ? (s(p["obfs"]) ?? "") : (s(p["obfs-password"]) ?? ""),
                    up: mbps(p["up"], v1 ? 100 : 0), down: mbps(p["down"], v1 ? 100 : 0),
                    sni: s(p["sni"]) ?? "", alpn: list(p["alpn"]) ?? (v1 ? "h3" : ""),
                    insecure: b(p["skip-cert-verify"]),
                    disableMtuDiscovery: b(p["disable-mtu-discovery"]),
                    recvWindow: i(p["recv-window"]) ?? 0, recvWindowConn: i(p["recv-window-conn"]) ?? 0)
                out.append(ProxyNode(groupID: groupID, name: name, type: v1 ? "hysteria" : "hysteria2",
                                     server: server, port: Int(ports) ?? 443, outbound: o))

            case "tuic":
                guard var server = s(p["server"]), let port = i(p["port"]) else { continue }
                var sni = s(p["sni"]) ?? ""
                if let ip = s(p["ip"]), !ip.isEmpty {
                    if sni.isEmpty, !server.isIPAddress { sni = server }
                    server = ip
                }
                let o = tuicOutbound(server: server, port: port, uuid: s(p["uuid"]) ?? "",
                                     password: s(p["password"]) ?? s(p["token"]) ?? "",
                                     congestion: s(p["congestion-controller"]) ?? "",
                                     udpRelay: s(p["udp-relay-mode"]) ?? "", sni: sni, alpn: list(p["alpn"]) ?? "",
                                     insecure: b(p["skip-cert-verify"]), disableSNI: b(p["disable-sni"]),
                                     reduceRTT: b(p["reduce-rtt"]))
                out.append(ProxyNode(groupID: groupID, name: name, type: "tuic", server: server, port: port, outbound: o))

            case "wireguard":
                guard let server = s(p["server"]), let port = i(p["port"]) else { continue }
                var addrs: [String] = []
                if let ip = s(p["ip"]) { addrs.append(ip.contains("/") ? ip : ip + "/32") }
                if let ip6 = s(p["ipv6"]) { addrs.append(ip6.contains("/") ? ip6 : ip6 + "/128") }
                let ep = wireguardEndpoint(localAddress: addrs.joined(separator: "\n"),
                                           privateKey: s(p["private-key"]) ?? "", mtu: i(p["mtu"]),
                                           server: server, port: port, peerPublicKey: s(p["public-key"]) ?? "",
                                           preShared: s(p["pre-shared-key"]), reserved: list(p["reserved"])?.replacingOccurrences(of: "\n", with: ",") ?? "")
                out.append(ProxyNode(groupID: groupID, name: name, type: "wireguard", server: server, port: port,
                                     outbound: ep, isEndpoint: true))
            default: continue
            }
        }
        return out
    }

    private static func clashV2Ray(_ p: [String: Any], type: String, groupID: UUID, globalFP: String) -> ProxyNode? {
        func s(_ v: Any?) -> String? {
            guard let v = v, !(v is NSNull) else { return nil }
            if let b = v as? Bool { return b ? "true" : "false" }
            return "\(v)"
        }
        let kind: V2Bean.Kind = type == "vmess" ? .vmess : (type == "vless" ? .vless : .trojan)
        var bean = V2Bean(kind: kind)
        if kind == .trojan { bean.security = "tls" }
        if kind == .vless { bean.packetEncoding = 2 }
        guard let server = s(p["server"]), let port = s(p["port"]).flatMap({ Int($0) }) else { return nil }
        bean.server = server; bean.port = port

        for (k, v) in p {
            switch k {
            case "name": bean.name = s(v) ?? ""
            case "password": if kind == .trojan { bean.uuid = s(v) ?? "" }
            case "uuid": if kind != .trojan { bean.uuid = s(v) ?? "" }
            case "alterId": if kind == .vmess { bean.alterId = Int(s(v) ?? "") ?? 0 }
            case "cipher": if kind == .vmess { bean.encryption = s(v) ?? "" }
            case "flow":
                if kind == .vless, let f = s(v), f.contains("xtls-rprx-vision") { bean.encryption = "xtls-rprx-vision" }
            case "packet-encoding":
                if kind != .trojan {
                    switch s(v) { case "packetaddr": bean.packetEncoding = 1; case "xudp": bean.packetEncoding = 2; default: bean.packetEncoding = 0 }
                }
            case "tls": if kind != .trojan { bean.security = (v as? Bool) == true ? "tls" : "" }
            case "servername", "sni": bean.sni = s(v) ?? ""
            case "alpn": bean.alpn = (v as? [Any])?.map { "\($0)" }.joined(separator: "\n") ?? ""
            case "skip-cert-verify": bean.allowInsecure = (v as? Bool) == true
            case "client-fingerprint": bean.utlsFingerprint = s(v) ?? ""
            case "reality-opts":
                if let m = v as? [String: Any] {
                    bean.security = "tls"
                    if let pk = s(m["public-key"]) { bean.realityPubKey = pk }
                    if let sid = s(m["short-id"]) { bean.realityShortId = sid }
                }
            case "network":
                switch s(v) {
                case "h2", "http": bean.type = "http"
                case "ws": bean.type = "ws"
                case "grpc": bean.type = "grpc"
                default: break
                }
            case "ws-opts":
                if let m = v as? [String: Any] {
                    if let h = m["headers"] as? [String: Any] {
                        for (hk, hv) in h where hk.lowercased() == "host" { bean.host = s(hv) ?? "" }
                    }
                    if let pa = s(m["path"]) { bean.path = pa }
                    if let ed = s(m["max-early-data"]), let n = Int(ed) { bean.wsMaxEarlyData = n }
                    if let eh = s(m["early-data-header-name"]) { bean.earlyDataHeaderName = eh }
                    if (m["v2ray-http-upgrade"] as? Bool) == true { bean.type = "httpupgrade" }
                }
            case "h2-opts":
                if let m = v as? [String: Any] {
                    if let h = m["host"] as? [Any] { bean.host = h.map { "\($0)" }.joined(separator: "\n") }
                    if let pa = s(m["path"]) { bean.path = pa }
                }
            case "http-opts":
                if let m = v as? [String: Any] {
                    if let pa = m["path"] as? [Any] { bean.path = pa.map { "\($0)" }.joined(separator: "\n") }
                    if let h = m["headers"] as? [String: Any] {
                        for (hk, hv) in h where hk.lowercased() == "host" {
                            bean.host = (hv as? [Any])?.map { "\($0)" }.joined(separator: "\n") ?? (s(hv) ?? "")
                        }
                    }
                }
            case "grpc-opts":
                if let m = v as? [String: Any], let sn = s(m["grpc-service-name"]) { bean.path = sn }
            case "smux":
                if let m = v as? [String: Any] {
                    bean.enableMux = s(m["enabled"]) == "true"
                    if let ms = s(m["max-streams"]), let n = Int(ms) { bean.muxConcurrency = n }
                    bean.muxPadding = s(m["padding"]) == "true"
                }
            case "ech-opts":
                if let m = v as? [String: Any] { bean.enableECH = s(m["enable"]) == "true" }
            default: break
            }
        }
        // "Fix ent" from RawUpdater
        if bean.isTLS, bean.sni.isEmpty, !bean.host.isEmpty, !bean.host.isIPAddress { bean.sni = bean.host }
        if !bean.realityPubKey.isEmpty, bean.utlsFingerprint.isEmpty {
            bean.utlsFingerprint = globalFP.isEmpty ? "chrome" : globalFP
        }
        return bean.node(groupID: groupID)
    }
}
