import Foundation

/// Port of the `toUri()` functions: produce a shareable link for a node when possible.
enum LinkExporter {
    static func link(for n: ProxyNode) -> String? {
        let o = n.outbound
        let name = n.displayName.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? ""
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? s }
        let host = n.server.contains(":") ? "[\(n.server)]" : n.server
        switch n.type {
        case "shadowsocks":
            let ui = Data("\(o["method"] ?? ""):\(o["password"] ?? "")".utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return "ss://\(ui)@\(host):\(n.port)#\(name)"
        case "trojan":
            var q: [String] = []
            if let t = o["transport"] as? [String: Any], let ty = t["type"] as? String { q.append("type=\(ty)") }
            if let tls = o["tls"] as? [String: Any], let sni = tls["server_name"] as? String { q.append("sni=\(sni)") }
            return "trojan://\(enc((o["password"] as? String) ?? ""))@\(host):\(n.port)" + (q.isEmpty ? "" : "?" + q.joined(separator: "&")) + "#\(name)"
        case "vless":
            var q = ["encryption=none"]
            if let f = o["flow"] as? String { q.append("flow=\(f)") }
            let tr = o["transport"] as? [String: Any]
            q.append("type=\((tr?["type"] as? String) ?? "tcp")")
            if let tls = o["tls"] as? [String: Any] {
                let reality = tls["reality"] as? [String: Any]
                q.append("security=\(reality != nil ? "reality" : "tls")")
                if let s = tls["server_name"] as? String { q.append("sni=\(s)") }
                if let r = reality { q.append("pbk=\(r["public_key"] ?? "")"); q.append("sid=\(r["short_id"] ?? "")") }
                if let u = tls["utls"] as? [String: Any], let fp = u["fingerprint"] as? String { q.append("fp=\(fp)") }
            }
            if let p = tr?["path"] as? String { q.append("path=\(p.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? p)") }
            if let h = (tr?["headers"] as? [String: Any])?["Host"] as? String { q.append("host=\(h)") }
            return "vless://\(o["uuid"] ?? "")@\(host):\(n.port)?\(q.joined(separator: "&"))#\(name)"
        case "vmess":
            let tr = o["transport"] as? [String: Any]
            let tls = o["tls"] as? [String: Any]
            let j: [String: Any] = [
                "v": "2", "ps": n.displayName, "add": n.server, "port": "\(n.port)", "id": o["uuid"] ?? "",
                "aid": "\(o["alter_id"] ?? 0)", "scy": o["security"] ?? "auto", "net": (tr?["type"] as? String) ?? "tcp",
                "host": (tr?["headers"] as? [String: Any])?["Host"] ?? "", "path": tr?["path"] ?? "",
                "tls": tls != nil ? "tls" : "", "sni": tls?["server_name"] ?? "",
            ]
            guard let d = try? JSONSerialization.data(withJSONObject: j) else { return nil }
            return "vmess://" + d.base64EncodedString()
        case "hysteria2":
            let pw = (o["password"] as? String) ?? ""
            var q: [String] = []
            if let tls = o["tls"] as? [String: Any] {
                if let s = tls["server_name"] as? String { q.append("sni=\(s)") }
                if (tls["insecure"] as? Bool) == true { q.append("insecure=1") }
            }
            if let ob = o["obfs"] as? [String: Any] { q.append("obfs=salamander"); q.append("obfs-password=\(ob["password"] ?? "")") }
            return "hy2://\(enc(pw))@\(host):\(n.port)" + (q.isEmpty ? "" : "?" + q.joined(separator: "&")) + "#\(name)"
        case "tuic":
            var q = ["congestion_control=\(o["congestion_control"] ?? "cubic")", "udp_relay_mode=\(o["udp_relay_mode"] ?? "native")"]
            if let tls = o["tls"] as? [String: Any], let s = tls["server_name"] as? String { q.append("sni=\(s)") }
            return "tuic://\(o["uuid"] ?? ""):\(enc((o["password"] as? String) ?? ""))@\(host):\(n.port)?\(q.joined(separator: "&"))#\(name)"
        case "anytls":
            var q: [String] = []
            if let tls = o["tls"] as? [String: Any], let s = tls["server_name"] as? String { q.append("sni=\(s)") }
            return "anytls://\(enc((o["password"] as? String) ?? ""))@\(host):\(n.port)" + (q.isEmpty ? "" : "?" + q.joined(separator: "&")) + "#\(name)"
        default: return nil
        }
    }
}
