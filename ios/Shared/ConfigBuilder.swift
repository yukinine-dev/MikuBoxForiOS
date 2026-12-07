import Foundation

let TAG_PROXY = "proxy"
let TAG_DIRECT = "direct"
let TAG_BYPASS = "bypass"
let TAG_MIXED = "mixed-in"
let TAG_TUN = "tun-in"

/// Port of ConfigBuilder.kt for iOS: one selected node (or a selector for a "selector" group),
/// user route rules, DNS split, TUN + mixed inbounds.
enum ConfigBuilder {

    struct BuildError: LocalizedError { let msg: String; var errorDescription: String? { msg } }

    static func build(node: ProxyNode, group: ProxyGroup?, groupNodes: [ProxyNode], allNodes: [ProxyNode] = [],
                      rules: [RouteRule], settings: AppSettings, forTest: Bool = false) throws -> String {
        let ipv6Mode = forTest ? 1 : settings.ipv6Mode

        func autoStrategy() -> String? {
            switch ipv6Mode {
            case 0: return "ipv4_only"
            case 1: return "prefer_ipv4"
            case 2: return "prefer_ipv6"
            case 3: return "ipv6_only"
            default: return nil
            }
        }

        var outbounds: [[String: Any]] = []
        var endpoints: [[String: Any]] = []
        var routeRules: [[String: Any]] = []
        var ruleSets: [String: [String: Any]] = [:]
        var dnsRules: [[String: Any]] = []
        var directForceDomains: [String] = []

        // MARK: proxy outbound(s)
        func add(_ n: ProxyNode, tag: String) {
            if n.type == "chain" {
                // entry → exit order; every hop dials through the previous one (sing-box `detour`)
                let ids = (n.outbound["chain"] as? [String]) ?? []
                let hops = ids.compactMap { id in allNodes.first { $0.id.uuidString == id && $0.type != "chain" } }
                for (i, h) in hops.enumerated() {
                    let t = i == hops.count - 1 ? tag : "\(tag)-hop\(i)"
                    add(h, tag: t)
                    if i > 0 {
                        let prev = "\(tag)-hop\(i - 1)"
                        if h.isEndpoint, let k = endpoints.lastIndex(where: { ($0["tag"] as? String) == t }) { endpoints[k]["detour"] = prev }
                        else if let k = outbounds.lastIndex(where: { ($0["tag"] as? String) == t }) { outbounds[k]["detour"] = prev }
                    }
                }
                return
            }
            var o = n.outbound
            o["tag"] = tag
            if n.isEndpoint { endpoints.append(o) } else {
                if settings.globalAllowInsecure, var tls = o["tls"] as? [String: Any] {
                    tls["insecure"] = true; o["tls"] = tls
                }
                outbounds.append(o)
            }
            if !n.server.isIPAddress && !n.server.isEmpty { directForceDomains.append("full:" + n.server) }
        }

        let useSelector = !forTest && (group?.isSelector ?? false) && groupNodes.count > 1
        if useSelector {
            var tags: [String] = []
            var used = Set<String>()
            for n in groupNodes {
                var t = n.displayName; var i = 0
                while used.contains(t) { i += 1; t = "\(n.displayName)-\(i)" }
                used.insert(t); tags.append(t)
                add(n, tag: t)
            }
            let sel = tags[groupNodes.firstIndex(where: { $0.id == node.id }) ?? 0]
            outbounds.append(["type": "selector", "tag": TAG_PROXY, "outbounds": tags, "default": sel])
        } else {
            add(node, tag: TAG_PROXY)
        }
        for t in [TAG_DIRECT, TAG_BYPASS] { outbounds.append(["type": "direct", "tag": t]) }

        // MARK: inbounds
        var inbounds: [[String: Any]] = []
        if !forTest {
            var tun: [String: Any] = [
                "type": "tun", "tag": TAG_TUN,
                "stack": settings.tunImplementation, "mtu": settings.mtu, "auto_route": true,
            ]
            switch ipv6Mode {
            case 0: tun["address"] = ["172.19.0.1/28"]
            case 3: tun["address"] = ["fdfe:dcba:9876::1/126"]
            default: tun["address"] = ["172.19.0.1/28", "fdfe:dcba:9876::1/126"]
            }
            inbounds.append(tun)
            inbounds.append(["type": "mixed", "tag": TAG_MIXED,
                             "listen": settings.allowAccess ? "0.0.0.0" : "127.0.0.1",
                             "listen_port": settings.mixedPort])
        }

        // MARK: user rules
        for r in rules.sorted(by: { $0.userOrder < $1.userOrder }) where r.enabled {
            var rule: [String: Any] = [:]
            var dnsRule: [String: Any] = [:]
            var domain: [String] = [], suffix: [String] = [], regex: [String] = [], keyword: [String] = []
            var setTags: [String] = [], ipCidr: [String] = []

            func rs(_ s: String) {
                let kind = s.hasPrefix("geoip:") ? "geoip" : "geosite"
                let name = String(s.dropFirst(kind.count + 1))
                let repo = kind == "geoip" ? "sing-geoip" : "sing-geosite"
                ruleSets[s] = ["type": "remote", "tag": s, "format": "binary",
                               "url": "https://raw.githubusercontent.com/SagerNet/\(repo)/rule-set/\(kind)-\(name).srs"]
                setTags.append(s)
            }
            for d in r.domains.listByLineOrComma() {
                if d.hasPrefix("geosite:") { rs(d) }
                else if d.hasPrefix("full:") { domain.append(String(d.dropFirst(5)).lowercased()) }
                else if d.hasPrefix("domain:") { suffix.append(String(d.dropFirst(7)).lowercased()) }
                else if d.hasPrefix("regexp:") { regex.append(String(d.dropFirst(7)).lowercased()) }
                else if d.hasPrefix("keyword:") { keyword.append(String(d.dropFirst(8)).lowercased()) }
                else { suffix.append(d.lowercased()) }
            }
            for ip in r.ip.listByLineOrComma() {
                if ip == "geoip:private" { rule["ip_is_private"] = true }
                else if ip.hasPrefix("geoip:") { rs(ip) }
                else { ipCidr.append(ip) }
            }
            for s in r.ruleSets.listByLineOrComma() { rs(s) }

            if !domain.isEmpty { rule["domain"] = domain; dnsRule["domain"] = domain }
            if !suffix.isEmpty { rule["domain_suffix"] = suffix; dnsRule["domain_suffix"] = suffix }
            if !regex.isEmpty { rule["domain_regex"] = regex; dnsRule["domain_regex"] = regex }
            if !keyword.isEmpty { rule["domain_keyword"] = keyword; dnsRule["domain_keyword"] = keyword }
            if !ipCidr.isEmpty { rule["ip_cidr"] = ipCidr }
            let domainSets = setTags.filter { $0.hasPrefix("geosite:") }
            if !setTags.isEmpty { rule["rule_set"] = setTags }
            if !domainSets.isEmpty { dnsRule["rule_set"] = domainSets }

            var ports: [Int] = [], ranges: [String] = []
            for p in r.port.listByLineOrComma() {
                if p.contains(":") || p.contains("-") { ranges.append(p.replacingOccurrences(of: "-", with: ":")) }
                else if let n = Int(p) { ports.append(n) }
            }
            if !ports.isEmpty { rule["port"] = ports }
            if !ranges.isEmpty { rule["port_range"] = ranges }
            if !r.network.isEmpty { rule["network"] = [r.network] }
            if !r.protocols.isEmpty { rule["protocol"] = r.protocols.listByLineOrComma() }

            if rule.isEmpty { continue }

            switch r.outbound {
            case .bypass:
                if !dnsRule.isEmpty { dnsRule["server"] = "dns-direct"; dnsRules.append(dnsRule) }
                rule["outbound"] = TAG_BYPASS
            case .proxy:
                if !dnsRule.isEmpty { dnsRule["server"] = "dns-remote"; dnsRules.append(dnsRule) }
                rule["outbound"] = TAG_PROXY
            case .block:
                if !dnsRule.isEmpty { dnsRule["action"] = "predefined"; dnsRule["rcode"] = "NOERROR"; dnsRules.append(dnsRule) }
                rule["action"] = "reject"
            }
            routeRules.append(rule)
        }

        // MARK: DNS
        func transport(_ address: String, tag: String) throws -> [String: Any] {
            let scheme = address.contains("://") ? String(address.components(separatedBy: "://")[0]) : ""
            let rest = scheme.isEmpty ? address : address.components(separatedBy: "://").dropFirst().joined(separator: "://")
            var o: [String: Any] = ["tag": tag]
            func hostPort(_ def: Int) {
                let cleaned = rest.components(separatedBy: "/").first ?? rest
                if cleaned.hasPrefix("["), let e = cleaned.firstIndex(of: "]") {
                    o["server"] = String(cleaned[cleaned.index(after: cleaned.startIndex)..<e])
                    let after = cleaned[cleaned.index(after: e)...]
                    o["server_port"] = after.hasPrefix(":") ? (Int(after.dropFirst()) ?? def) : def
                } else if cleaned.filter({ $0 == ":" }).count > 1 {
                    o["server"] = cleaned; o["server_port"] = def
                } else if let c = cleaned.lastIndex(of: ":") {
                    o["server"] = String(cleaned[..<c]); o["server_port"] = Int(cleaned[cleaned.index(after: c)...]) ?? def
                } else { o["server"] = cleaned; o["server_port"] = def }
            }
            if address == "local" { o["type"] = "local"; return o }
            switch scheme {
            case "dhcp": o["type"] = "dhcp"
            case "tcp": o["type"] = "tcp"; hostPort(53)
            case "tls": o["type"] = "tls"; hostPort(853)
            case "quic": o["type"] = "quic"; hostPort(853)
            case "https", "http", "h3":
                o["type"] = scheme == "h3" ? "h3" : "https"
                if let u = URL(string: "https://" + rest), let h = u.host {
                    o["server"] = h; o["server_port"] = u.port ?? 443
                    if !u.path.isEmpty && u.path != "/" { o["path"] = u.path }
                } else { hostPort(443) }
            default: o["type"] = "udp"; hostPort(53)
            }
            return o
        }
        func dnsList(_ s: String) -> [String] {
            s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        }
        let remote = dnsList(settings.remoteDns), direct = dnsList(settings.directDns)
        guard let directFirst = direct.first else { throw BuildError(msg: "No direct DNS, check your settings!") }
        if !forTest, remote.isEmpty { throw BuildError(msg: "No remote DNS, check your settings!") }

        for r in remote {
            let a = r.contains("://") ? String(r.components(separatedBy: "://").dropFirst().joined(separator: "://")) : r
            if let h = URL(string: "https://" + a)?.host, !h.isIPAddress { directForceDomains.append("full:" + h) }
        }

        var dnsServers: [[String: Any]] = []
        var local: [String: Any] = ["type": "local", "tag": "dns-local"]
        dnsServers.append(local)
        var d = try transport(directFirst, tag: "dns-direct")
        // no `detour` to the empty direct outbound: sing-box rejects it ("detour to an empty direct outbound makes no sense")
        d["domain_resolver"] = "dns-local"
        dnsServers.append(d)
        if !forTest, let r = remote.first {
            var rs = try transport(r, tag: "dns-remote")
            rs["domain_resolver"] = "dns-direct"
            dnsServers.append(rs)
        }

        var finalDNSRules: [[String: Any]] = []
        if forTest {
            // no rules
        } else {
            if settings.enableDnsRouting { finalDNSRules.append(contentsOf: dnsRules) }
            if settings.enableFakeDns {
                dnsServers.append(["type": "fakeip", "tag": "dns-fake",
                                   "inet4_range": "198.18.0.0/15", "inet6_range": "fc00::/18"])
                finalDNSRules.append(["inbound": [TAG_TUN], "server": "dns-fake",
                                      "disable_cache": true, "query_type": ["A", "AAAA"]])
            }
            // avoid loopback: anything resolving the outbound's own server goes direct
            finalDNSRules.insert(["outbound": ["any"], "server": "dns-direct"], at: 0)
            let force = Array(Set(directForceDomains))
            if !force.isEmpty {
                var fr: [String: Any] = ["server": "dns-direct"]
                var full: [String] = []
                for f in force where f.hasPrefix("full:") { full.append(String(f.dropFirst(5)).lowercased()) }
                fr["domain"] = full
                finalDNSRules.insert(fr, at: 0)
            }
        }

        var dns: [String: Any] = ["servers": dnsServers, "rules": finalDNSRules,
                                  "final": forTest ? "dns-direct" : "dns-remote",
                                  "independent_cache": true]
        if let s = autoStrategy() { dns["strategy"] = s }

        // MARK: route
        var builtin: [[String: Any]] = []
        if !forTest {
            let listen = [TAG_TUN, TAG_MIXED]
            if settings.trafficSniffing { builtin.append(["inbound": listen, "action": "sniff"]) }
            if settings.resolveDestination { builtin.append(["inbound": listen, "action": "resolve"]) }
            builtin.append(["port": [53], "action": "hijack-dns"])
            builtin.append(["protocol": ["dns"], "action": "hijack-dns"])
        }
        var tail: [[String: Any]] = []
        if !forTest {
            if settings.bypassLanInCore { tail.append(["ip_is_private": true, "outbound": TAG_BYPASS]) }
            tail.append(["ip_cidr": ["224.0.0.0/3", "ff00::/8"], "action": "reject"])
        }
        let route: [String: Any] = [
            "auto_detect_interface": true,
            "default_domain_resolver": "dns-direct",
            "rules": builtin + routeRules + tail,
            "rule_set": Array(ruleSets.values),
            "final": TAG_PROXY,
        ]

        var cfg: [String: Any] = [
            "log": ["level": ["panic", "warn", "info", "debug", "trace"][min(max(settings.logLevel, 0), 4)],
                    "timestamp": true],
            "dns": dns, "inbounds": inbounds, "outbounds": outbounds, "route": route,
        ]
        if !endpoints.isEmpty { cfg["endpoints"] = endpoints }
        if !forTest && settings.enableClashAPI {
            cfg["experimental"] = ["clash_api": ["external_controller": "127.0.0.1:9090"]]
        }
        // cache file keeps selector choice & fakeip across restarts
        var exp = (cfg["experimental"] as? [String: Any]) ?? [:]
        exp["cache_file"] = ["enabled": true, "path": "cache.db"]
        cfg["experimental"] = exp

        // global custom config (JSON merge, same semantic as Util.mergeJSON)
        if !forTest, let data = settings.globalCustomConfig.data(using: .utf8), !settings.globalCustomConfig.isEmpty,
           let extra = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            cfg = mergeJSON(cfg, extra)
        }

        let out = try JSONSerialization.data(withJSONObject: cfg, options: [.sortedKeys, .prettyPrinted])
        return String(decoding: out, as: UTF8.self)
    }

    static func mergeJSON(_ base: [String: Any], _ extra: [String: Any]) -> [String: Any] {
        var r = base
        for (k, v) in extra {
            if let a = r[k] as? [String: Any], let b = v as? [String: Any] { r[k] = mergeJSON(a, b) }
            else if let a = r[k] as? [Any], let b = v as? [Any] { r[k] = a + b }
            else { r[k] = v }
        }
        return r
    }
}
