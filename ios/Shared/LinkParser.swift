import Foundation

/// Port of the per-protocol `parse*` functions (V2RayFmt, ShadowsocksFmt, HysteriaFmt, ...).
enum LinkParser {

    static func parse(_ rawLine: String, groupID: UUID) -> ProxyNode? {
        let link = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let schemeEnd = link.range(of: "://") else { return nil }
        let scheme = link[..<schemeEnd.lowerBound].lowercased()
        do {
            switch scheme {
            case "vmess", "vless": return try parseV2Ray(link, groupID: groupID)
            case "trojan": return try parseTrojan(link, groupID: groupID)
            case "ss": return try parseShadowsocks(link, groupID: groupID)
            case "socks", "socks4", "socks4a", "socks5": return try parseSocks(link, groupID: groupID)
            case "http", "https": return try parseHttpProxy(link, groupID: groupID)
            case "hysteria": return try parseHysteria1(link, groupID: groupID)
            case "hysteria2", "hy2": return try parseHysteria2(link, groupID: groupID)
            case "tuic": return try parseTuic(link, groupID: groupID)
            case "anytls": return try parseAnyTLS(link, groupID: groupID)
            case _ where scheme.hasPrefix("naive+"): return try parseNaive(link, groupID: groupID)
            case "wireguard", "wg": return try parseWireGuardURI(link, groupID: groupID)
            default: return nil
            }
        } catch {
            return nil
        }
    }

    // MARK: VMess / VLESS

    static func parseV2Ray(_ link: String, groupID: UUID) throws -> ProxyNode {
        if !link.contains("?"), link.hasPrefix("vmess://"), let b = try? parseV2RayN(link) {
            return b.node(groupID: groupID)
        }
        if link.hasPrefix("vmess://"), let b = try? parseKitsunebi(link) {
            return b.node(groupID: groupID)
        }
        var bean = V2Bean(kind: link.hasPrefix("vless://") ? .vless : .vmess)
        guard let url = ParsedURL(link) else { throw ParseError("invalid link") }
        if !url.password.isEmpty {
            // v2fly issue 26 format
            bean.server = url.host
            bean.port = url.port ?? 443
            bean.name = url.fragment
            var protocolName = url.username
            bean.type = protocolName
            bean.alterId = Int(url.password.components(separatedBy: "-").last ?? "0") ?? 0
            bean.uuid = url.password.components(separatedBy: "-").dropLast().joined(separator: "-")
            if protocolName.hasSuffix("+tls") {
                bean.security = "tls"
                protocolName = String(protocolName.dropLast(4))
                if let s = url.q("tlsServerName"), !s.isEmpty { bean.sni = s }
            }
            switch protocolName {
            case "http":
                if let p = url.q("path") { bean.path = p }
                if let h = url.q("host") { bean.host = h.replacingOccurrences(of: "|", with: ",") }
            case "ws", "httpupgrade":
                if let p = url.q("path") { bean.path = p }
                if let h = url.q("host") { bean.host = h }
            case "grpc":
                if let s = url.q("serviceName") { bean.path = s }
            default: break
            }
        } else {
            parseDuckSoft(&bean, url)
        }
        return bean.node(groupID: groupID)
    }

    static func parseDuckSoft(_ b: inout V2Bean, _ url: ParsedURL) {
        b.server = url.host
        b.port = url.port ?? 443
        b.name = url.fragment
        if b.kind == .trojan { b.uuid = url.username } else { b.uuid = url.username }

        let trimmedPath = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        if !trimmedPath.isEmpty { b.path = trimmedPath }

        b.type = url.q("type") ?? "tcp"
        if b.type == "h2" || url.q("headerType") == "http" { b.type = "http" }

        var sec = url.q("security") ?? ""
        if sec.isEmpty { sec = b.kind == .trojan ? "tls" : "none" }
        if sec == "tls" || sec == "reality" {
            b.security = "tls"
            if let v = url.q("allowInsecure") { b.allowInsecure = v == "1" || v == "true" }
            if let v = url.q("sni") { b.sni = v }
            if let v = url.q("host"), b.sni.isEmpty { b.sni = v }
            if let v = url.q("alpn") { b.alpn = v }
            if let v = url.q("cert") { b.certificates = v }
            if let v = url.q("pbk") { b.realityPubKey = v }
            if let v = url.q("sid") { b.realityShortId = v }
        } else {
            b.security = ""
        }
        switch b.type {
        case "http", "httpupgrade":
            if let v = url.q("host") { b.host = v }
            if let v = url.q("path") { b.path = v }
        case "ws":
            if let v = url.q("host") { b.host = v }
            if let v = url.q("path") { b.path = v }
            if let ed = url.q("ed"), let n = Int(ed) {
                b.wsMaxEarlyData = n
                if let eh = url.q("eh") { b.earlyDataHeaderName = eh }
            }
        case "grpc":
            if let v = url.q("serviceName") { b.path = v }
        default: break
        }
        if b.kind == .vmess, let e = url.q("encryption") { b.encryption = e }
        if let pe = url.q("packetEncoding") {
            if pe == "packet" || pe == "packetaddr" { b.packetEncoding = 1 }
            if pe == "xudp" { b.packetEncoding = 2 }
        }
        if let f = url.q("flow"), b.kind == .vless {
            b.encryption = f.hasSuffix("-udp443") ? String(f.dropLast(7)) : f
        }
        if let fp = url.q("fp") { b.utlsFingerprint = fp }
        if b.kind == .vless, b.encryption.isEmpty { b.encryption = "" }
    }

    private struct VmessQR: Decodable {
        var ps: String?, add: String?, id: String?, scy: String?, net: String?, type: String?
        var host: String?, path: String?, tls: String?, sni: String?, alpn: String?, fp: String?
        var port: FlexString?, aid: FlexString?
    }
    /// v2rayN encodes numbers either as strings or ints.
    private struct FlexString: Decodable {
        let value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { value = s }
            else if let i = try? c.decode(Int.self) { value = String(i) }
            else { value = "" }
        }
    }

    static func parseV2RayN(_ link: String) throws -> V2Bean {
        guard let text = String(link.dropFirst("vmess://".count)).decodeBase64UrlSafe() else {
            throw ParseError("bad base64")
        }
        if text.contains("= vmess") { return try parseCsvVMess(text) }
        guard let q = try? JSONDecoder().decode(VmessQR.self, from: Data(text.utf8)),
              let add = q.add, !add.isEmpty, let port = q.port?.value, !port.isEmpty,
              let id = q.id, !id.isEmpty, let net = q.net, !net.isEmpty else {
            throw ParseError("invalid VmessQRCode")
        }
        var b = V2Bean(kind: .vmess)
        b.name = q.ps ?? ""
        b.server = add
        b.port = Int(port) ?? 443
        b.encryption = q.scy ?? ""
        b.uuid = id
        b.alterId = Int(q.aid?.value ?? "0") ?? 0
        b.type = net
        b.host = q.host ?? ""
        b.path = q.path ?? ""
        if net == "tcp", q.type == "http" { b.type = "http" }
        if q.tls == "tls" || q.tls == "reality" {
            b.security = "tls"
            b.sni = (q.sni?.isEmpty == false) ? q.sni! : b.host
            b.alpn = q.alpn ?? ""
            b.utlsFingerprint = q.fp ?? ""
        }
        return b
    }

    private static func parseCsvVMess(_ csv: String) throws -> V2Bean {
        let args = csv.components(separatedBy: ",")
        guard args.count >= 5, let port = Int(args[2]) else { throw ParseError("bad csv") }
        var b = V2Bean(kind: .vmess)
        b.server = args[1]; b.port = port; b.encryption = args[3]
        b.uuid = args[4].replacingOccurrences(of: "\"", with: "")
        for it in args.dropFirst(5) {
            if it == "over-tls=true" { b.security = "tls" }
            else if it.hasPrefix("tls-host=") { b.host = String(it.dropFirst(9)) }
            else if it.hasPrefix("obfs=") { b.type = String(it.dropFirst(5)) }
            else if it.hasPrefix("obfs-path=") || it.contains("Host:") {
                if let r = it.range(of: "obfs-path=\"") {
                    b.path = String(it[r.upperBound...]).components(separatedBy: "\"obfs").first ?? ""
                }
                if let r = it.range(of: "Host:") {
                    b.host = String(it[r.upperBound...]).components(separatedBy: "[").first ?? ""
                }
            }
        }
        return b
    }

    private static func parseKitsunebi(_ link: String) throws -> V2Bean {
        var result = String(link.dropFirst("vmess://".count))
        let hasQuery = result.contains("?")
        if let q = result.firstIndex(of: "?") { result = String(result[..<q]) }
        guard let dec = result.decodeBase64UrlSafe() else { throw ParseError("not kitsunebi") }
        let arr1 = dec.components(separatedBy: "@")
        guard arr1.count == 2 else { throw ParseError("invalid kitsunebi format") }
        let arr21 = arr1[0].components(separatedBy: ":")
        guard arr21.count == 2, arr1[1].contains(":"),
              let port = Int(arr1[1].components(separatedBy: ":").last ?? "") else { throw ParseError("invalid kitsunebi format") }
        let host = arr1[1].components(separatedBy: ":").dropLast().joined(separator: ":")
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        var b = V2Bean(kind: .vmess)
        b.server = host; b.port = port; b.uuid = arr21[1]; b.encryption = arr21[0]
        if hasQuery, let url = ParsedURL("https://localhost/path?" + (link.components(separatedBy: "?").dropFirst().joined(separator: "?"))) {
            if let v = url.q("remarks") { b.name = v }
            if let v = url.q("alterId") { b.alterId = Int(v) ?? 0 }
            if let v = url.q("path") { b.path = v }
            if url.q("tls") != nil { b.security = "tls" }
            if let v = url.q("allowInsecure") { b.allowInsecure = v == "1" || v == "true" }
            if let o = url.q("obfs") {
                b.type = o.replacingOccurrences(of: "websocket", with: "ws").replacingOccurrences(of: "none", with: "tcp")
                if b.type == "ws", let p = url.q("obfsParam") {
                    if p.hasPrefix("{"),
                       let j = try? JSONSerialization.jsonObject(with: Data(p.utf8)) as? [String: Any] {
                        b.host = (j["Host"] as? String) ?? ""
                    } else if b.security == "tls" { b.sni = p }
                }
            }
        }
        return b
    }

    // MARK: Trojan

    static func parseTrojan(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link) else { throw ParseError("invalid trojan link") }
        var b = V2Bean(kind: .trojan)
        parseDuckSoft(&b, url)
        if let v = url.q("allowInsecure") { if v == "1" || v == "true" { b.allowInsecure = true } }
        if let p = url.q("peer"), !p.isEmpty { b.sni = p }
        return b.node(groupID: groupID)
    }

    // MARK: Shadowsocks

    static func parseShadowsocks(_ link: String, groupID: UUID) throws -> ProxyNode {
        let beforeFrag = link.components(separatedBy: "#").first ?? link
        var method = "", password = "", server = "", port = 0, plugin = "", name = ""
        if beforeFrag.contains("@") {
            guard var url = ParsedURL(link) else { throw ParseError("invalid ss link") }
            if url.username.isEmpty {
                // jms style: whole authority is base64
                let body = String(beforeFrag.dropFirst("ss://".count))
                guard let dec = body.decodeBase64UrlSafe(), var u2 = ParsedURL("https://" + dec) else {
                    throw ParseError("invalid jms link")
                }
                u2.fragment = url.fragment
                url = u2
            }
            server = url.host; port = url.port ?? 0
            plugin = url.q("plugin") ?? ""
            name = url.fragment
            if !url.password.isEmpty {
                method = url.username; password = url.password
            } else {
                guard let mp = url.username.decodeBase64UrlSafe() else { throw ParseError("bad userinfo") }
                method = mp.components(separatedBy: ":").first ?? ""
                password = mp.components(separatedBy: ":").dropFirst().joined(separator: ":")
            }
        } else {
            // v2rayN style: ss://BASE64(method:pass@host:port)#name
            let body = String(beforeFrag.dropFirst("ss://".count))
            guard let dec = body.decodeBase64UrlSafe(), let url = ParsedURL("https://" + dec) else {
                throw ParseError("invalid v2rayN ss link")
            }
            server = url.host; port = url.port ?? 0
            method = url.username; password = url.password
            if let h = link.range(of: "#") { name = String(link[h.upperBound...]).unUrlSafe }
        }
        guard !server.isEmpty, port > 0 else { throw ParseError("bad ss") }
        return ProxyNode(groupID: groupID, name: name, type: "shadowsocks", server: server, port: port,
                         outbound: shadowsocksOutbound(server: server, port: port, method: method,
                                                       password: password, plugin: plugin))
    }

    // MARK: SOCKS / HTTP

    static func parseSocks(_ link: String, groupID: UUID) throws -> ProxyNode {
        let rest = link.components(separatedBy: "://").dropFirst().joined(separator: "://")
        guard let url = ParsedURL("http://" + rest) else { throw ParseError("bad socks") }
        var user = url.username, pass = url.password
        if pass.isEmpty, !user.isEmpty, let dec = user.decodeBase64UrlSafe(), dec.contains(":") {
            user = dec.components(separatedBy: ":").first ?? ""
            pass = dec.components(separatedBy: ":").dropFirst().joined(separator: ":")
        }
        var version = "5"
        if link.hasPrefix("socks4a://") { version = "4a" } else if link.hasPrefix("socks4://") { version = "4" }
        var o: [String: Any] = ["type": "socks", "server": url.host, "server_port": url.port ?? 1080, "version": version]
        if !user.isEmpty { o["username"] = user }
        if !pass.isEmpty { o["password"] = pass }
        return ProxyNode(groupID: groupID, name: url.fragment, type: "socks", server: url.host,
                         port: url.port ?? 1080, outbound: o)
    }

    static func parseHttpProxy(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link) else { throw ParseError("bad http") }
        var b = V2Bean(kind: .http)
        b.server = url.host
        b.port = url.port ?? (url.scheme == "https" ? 443 : 80)
        b.username = url.username; b.password = url.password
        b.name = url.fragment
        if url.scheme == "https" { b.security = "tls"; b.sni = url.q("sni") ?? "" }
        return b.node(groupID: groupID)
    }

    // MARK: Hysteria

    static func parseHysteria1(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link.replacingOccurrences(of: "hysteria://", with: "https://")) else {
            throw ParseError("invalid hysteria link")
        }
        let ports = url.q("mport") ?? String(url.port ?? 443)
        let o = hysteriaOutbound(
            version: 1, server: url.host, ports: ports, auth: url.q("auth") ?? "",
            obfs: url.q("obfsParam") ?? "", up: Int(url.q("upmbps") ?? "") ?? 10,
            down: Int(url.q("downmbps") ?? "") ?? 50, sni: url.q("peer") ?? "",
            alpn: url.q("alpn") ?? "", insecure: ["1", "true"].contains(url.q("insecure") ?? ""))
        return ProxyNode(groupID: groupID, name: url.fragment, type: "hysteria", server: url.host,
                         port: Int(ports) ?? url.port ?? 443, outbound: o)
    }

    static func parseHysteria2(_ link: String, groupID: UUID) throws -> ProxyNode {
        let norm = link.replacingOccurrences(of: "hysteria2://", with: "https://")
            .replacingOccurrences(of: "hy2://", with: "https://")
        guard let url = ParsedURL(norm) else { throw ParseError("invalid hysteria2 link") }
        let auth = url.password.isEmpty ? url.username : url.username + ":" + url.password
        let ports = url.q("mport") ?? String(url.port ?? 443)
        let o = hysteriaOutbound(
            version: 2, server: url.host, ports: ports, auth: auth, obfs: url.q("obfs-password") ?? "",
            up: 0, down: 0, sni: url.q("sni") ?? "", alpn: url.q("alpn") ?? "",
            insecure: ["1", "true"].contains(url.q("insecure") ?? ""))
        return ProxyNode(groupID: groupID, name: url.fragment, type: "hysteria2", server: url.host,
                         port: Int(ports) ?? url.port ?? 443, outbound: o)
    }

    // MARK: Naive (native sing-box outbound, as in upstream NaiveFmt.kt)

    static func parseNaive(_ link: String, groupID: UUID) throws -> ProxyNode {
        let proto = String(link.components(separatedBy: "+").dropFirst().joined(separator: "+").components(separatedBy: ":").first ?? "https")
        guard let url = ParsedURL("https://" + (link.components(separatedBy: "://").dropFirst().joined(separator: "://"))) else {
            throw ParseError("Invalid naive link")
        }
        var o: [String: Any] = ["type": "naive", "server": url.host, "server_port": url.port ?? 443]
        if !url.username.isEmpty { o["username"] = url.username }
        if !url.password.isEmpty { o["password"] = url.password }
        if proto == "quic" { o["quic"] = true }
        if let n = Int(url.q("insecure-concurrency") ?? ""), n > 0 { o["insecure_concurrency"] = n }
        if let h = url.q("extra-headers") {
            var headers: [String: String] = [:]
            for line in h.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
                if let i = line.firstIndex(of: ":"), i != line.startIndex {
                    headers[line[..<i].trimmingCharacters(in: .whitespaces)] = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
                }
            }
            if !headers.isEmpty { o["extra_headers"] = headers }
        }
        var tls: [String: Any] = ["enabled": true]
        if let s = url.q("sni"), !s.isEmpty { tls["server_name"] = s }
        if let c = url.q("cert"), !c.isEmpty { tls["certificate"] = c }
        o["tls"] = tls
        return ProxyNode(groupID: groupID, name: url.fragment, type: "naive", server: url.host, port: url.port ?? 443, outbound: o)
    }

    // MARK: TUIC / AnyTLS / WireGuard

    static func parseTuic(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link.replacingOccurrences(of: "tuic://", with: "https://")) else {
            throw ParseError("invalid tuic link")
        }
        var uuid = url.username, token = url.password
        if uuid.contains(":") {
            let parts = uuid.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            uuid = String(parts[0]); token = parts.count > 1 ? String(parts[1]) : ""
        }
        let o = tuicOutbound(server: url.host, port: url.port ?? 443, uuid: uuid, password: token,
                             congestion: url.q("congestion_control") ?? "", udpRelay: url.q("udp_relay_mode") ?? "",
                             sni: url.q("sni") ?? "", alpn: url.q("alpn") ?? "",
                             insecure: url.q("allow_insecure") == "1", disableSNI: url.q("disable_sni") == "1",
                             reduceRTT: false)
        return ProxyNode(groupID: groupID, name: url.fragment, type: "tuic", server: url.host,
                         port: url.port ?? 443, outbound: o)
    }

    static func parseAnyTLS(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link.replacingOccurrences(of: "anytls://", with: "https://")) else {
            throw ParseError("invalid anytls link")
        }
        let o = anytlsOutbound(server: url.host, port: url.port ?? 443, password: url.username,
                               sni: url.q("sni") ?? "", alpn: "",
                               insecure: ["1", "true"].contains(url.q("insecure") ?? ""),
                               fingerprint: url.q("fp") ?? "")
        return ProxyNode(groupID: groupID, name: url.fragment, type: "anytls", server: url.host,
                         port: url.port ?? 443, outbound: o)
    }

    /// wireguard://privkey@host:port?publickey=..&address=..&mtu=..&reserved=..#name  (common client format)
    static func parseWireGuardURI(_ link: String, groupID: UUID) throws -> ProxyNode {
        guard let url = ParsedURL(link.replacingOccurrences(of: "wg://", with: "wireguard://")) else {
            throw ParseError("invalid wireguard link")
        }
        let pub = url.q("publickey") ?? url.q("public_key") ?? ""
        guard !pub.isEmpty else { throw ParseError("no peer public key") }
        let ep = wireguardEndpoint(localAddress: url.q("address") ?? url.q("ip") ?? "10.0.0.2/32",
                                   privateKey: url.username, mtu: Int(url.q("mtu") ?? ""),
                                   server: url.host, port: url.port ?? 51820, peerPublicKey: pub,
                                   preShared: url.q("presharedkey"), reserved: url.q("reserved") ?? "")
        return ProxyNode(groupID: groupID, name: url.fragment, type: "wireguard", server: url.host,
                         port: url.port ?? 51820, outbound: ep, isEndpoint: true)
    }
}
