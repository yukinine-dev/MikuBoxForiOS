import Foundation

/// App Group shared by the app and the Packet Tunnel extension.
enum AppGroup {
    static let id = "group.top.uwu.mikubox"
    /// The embedded extension's real bundle id (re-signing tools rewrite ids, so never assume it).
    static var tunnelBundleId: String {
        if let plugins = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil),
           let appex = items.first(where: { $0.pathExtension == "appex" }),
           let id = Bundle(url: appex)?.bundleIdentifier { return id }
        let id = Bundle.main.bundleIdentifier ?? "top.uwu.mikubox"
        return id.hasSuffix(".PacketTunnel") ? id : id + ".PacketTunnel"
    }

    static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}

// MARK: - Proxy node (port of ProxyEntity + AbstractBean)

/// A single proxy. Instead of porting every Kotlin "Bean" class we keep the
/// ready-made sing-box outbound (or endpoint, for WireGuard) as JSON, plus the
/// handful of fields the UI needs.
struct ProxyNode: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var groupID: UUID
    var name: String
    /// sing-box type: vless, vmess, trojan, shadowsocks, hysteria2, ...
    var type: String
    var server: String
    var port: Int
    /// Full sing-box outbound/endpoint object, serialised JSON (tag is assigned at build time).
    var outboundJSON: String
    var isEndpoint: Bool = false
    var userOrder: Int = 0
    /// Last URL-test result in ms. nil = untested, -1 = failed.
    var latency: Int? = nil

    var displayName: String { name.isEmpty ? "\(server):\(port)" : name }
    var displayAddress: String { server.contains(":") ? "[\(server)]:\(port)" : "\(server):\(port)" }

    var typeLabel: String {
        switch type {
        case "shadowsocks": return "Shadowsocks"
        case "vmess": return "VMess"
        case "vless": return "VLESS"
        case "trojan": return "Trojan"
        case "hysteria": return "Hysteria"
        case "hysteria2": return "Hysteria2"
        case "tuic": return "TUIC"
        case "wireguard": return "WireGuard"
        case "anytls": return "AnyTLS"
        case "shadowtls": return "ShadowTLS"
        case "socks": return "SOCKS"
        case "naive": return "Naive"
        case "http": return "HTTP"
        case "ssh": return "SSH"
        case "chain": return "Chain"
        default: return type.uppercased()
        }
    }

    var outbound: [String: Any] {
        guard let d = outboundJSON.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    /// Identity used for de-duplication (ignores name).
    var dedupKey: String {
        var o = outbound
        o.removeValue(forKey: "tag")
        let d = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
        return String(data: d, encoding: .utf8) ?? outboundJSON
    }

    init(groupID: UUID, name: String, type: String, server: String, port: Int,
         outbound: [String: Any], isEndpoint: Bool = false) {
        self.groupID = groupID
        self.name = name
        self.type = type
        self.server = server
        self.port = port
        self.isEndpoint = isEndpoint
        let d = (try? JSONSerialization.data(withJSONObject: outbound, options: [.sortedKeys])) ?? Data("{}".utf8)
        self.outboundJSON = String(data: d, encoding: .utf8) ?? "{}"
    }
}

// MARK: - Groups / subscriptions (port of ProxyGroup + SubscriptionBean)

enum GroupType: Int, Codable { case basic = 0, subscription = 1 }
enum GroupOrder: Int, Codable { case origin = 0, byName = 1, byDelay = 2 }

struct SubscriptionConfig: Codable, Hashable {
    var link: String = ""
    var customUserAgent: String = ""
    var deduplication: Bool = false
    var updateWhenConnectedOnly: Bool = false
    var autoUpdate: Bool = false
    /// minutes, same default as Android (1440 = 1 day)
    var autoUpdateDelay: Int = 1440
    /// unix seconds
    var lastUpdated: Int = 0
    /// raw `Subscription-Userinfo` header: "upload=..; download=..; total=..; expire=.."
    var subscriptionUserinfo: String = ""
    /// Fallbacks used when the header is missing (profile-title / SIP008 style)
    var bytesUsed: Int64 = 0
    var bytesRemaining: Int64 = 0
    var expiryDate: Int = 0
    /// `Profile-Update-Interval` header (hours), when the provider sets it
    var providerUpdateIntervalHours: Int = 0
    /// `Profile-Web-Page-Url` / support url if provided
    var webPageURL: String = ""
    /// Send x-hwid / x-device-* headers (Happ / Remnawave-style panels require them)
    var sendHWID: Bool = false

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        link = try c.decodeIfPresent(String.self, forKey: .link) ?? ""
        customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent) ?? ""
        deduplication = try c.decodeIfPresent(Bool.self, forKey: .deduplication) ?? false
        updateWhenConnectedOnly = try c.decodeIfPresent(Bool.self, forKey: .updateWhenConnectedOnly) ?? false
        autoUpdate = try c.decodeIfPresent(Bool.self, forKey: .autoUpdate) ?? false
        autoUpdateDelay = try c.decodeIfPresent(Int.self, forKey: .autoUpdateDelay) ?? 1440
        lastUpdated = try c.decodeIfPresent(Int.self, forKey: .lastUpdated) ?? 0
        subscriptionUserinfo = try c.decodeIfPresent(String.self, forKey: .subscriptionUserinfo) ?? ""
        bytesUsed = try c.decodeIfPresent(Int64.self, forKey: .bytesUsed) ?? 0
        bytesRemaining = try c.decodeIfPresent(Int64.self, forKey: .bytesRemaining) ?? 0
        expiryDate = try c.decodeIfPresent(Int.self, forKey: .expiryDate) ?? 0
        providerUpdateIntervalHours = try c.decodeIfPresent(Int.self, forKey: .providerUpdateIntervalHours) ?? 0
        webPageURL = try c.decodeIfPresent(String.self, forKey: .webPageURL) ?? ""
        sendHWID = try c.decodeIfPresent(Bool.self, forKey: .sendHWID) ?? false
    }
}

struct ProxyGroup: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var userOrder: Int = 0
    var name: String
    var type: GroupType = .basic
    var subscription: SubscriptionConfig? = nil
    var order: GroupOrder = .origin
    var isSelector: Bool = false

    var isSubscription: Bool { type == .subscription }
}

// MARK: - Subscription metrics (port of GroupViewModel.parseSubMetrics)

enum SubHealth { case ok, warn, err, local }

struct SubMetrics {
    var hasQuota = false
    var used: Int64 = 0
    var total: Int64 = 0
    var percent = 0
    var daysLeft: Int? = nil
    var health: SubHealth = .ok
    var expireDate: Date? = nil
}

extension ProxyGroup {
    func metrics(now: Date = Date()) -> SubMetrics {
        guard type == .subscription else { return SubMetrics(health: .local) }
        guard let sub = subscription else { return SubMetrics() }

        var used: Int64 = 0, total: Int64 = 0, expire: Int64 = 0

        if sub.bytesUsed > 0 || sub.bytesRemaining > 0 {
            used = max(sub.bytesUsed, 0)
            let remain = max(sub.bytesRemaining, 0)
            total = remain > 0 ? used + remain : 0
            if sub.expiryDate > 0 { expire = Int64(sub.expiryDate) }
        } else if !sub.subscriptionUserinfo.isEmpty {
            let info = sub.subscriptionUserinfo
            func extract(_ key: String) -> Int64? {
                guard let re = try? NSRegularExpression(pattern: "\(key)=([0-9]+)", options: .caseInsensitive),
                      let m = re.firstMatch(in: info, range: NSRange(info.startIndex..., in: info)),
                      let r = Range(m.range(at: 1), in: info) else { return nil }
                return Int64(info[r])
            }
            used = (extract("upload") ?? 0) + (extract("download") ?? 0)
            total = extract("total") ?? 0
            expire = extract("expire") ?? 0
        }

        let hasQuota = used > 0 || total > 0
        let pct = total > 0 ? Int(min(max(used * 100 / total, 0), 100)) : 0
        var days: Int? = nil
        var expireDate: Date? = nil
        if expire > 0 {
            expireDate = Date(timeIntervalSince1970: TimeInterval(expire))
            let diff = expire - Int64(now.timeIntervalSince1970)
            days = diff <= 0 ? 0 : Int((diff + 86399) / 86400)
        }
        var health = SubHealth.ok
        if (days != nil && days! <= 0) || (total > 0 && used >= total) {
            health = .err
        } else if (days != nil && days! <= 5) || (total > 0 && pct >= 80) {
            health = .warn
        }
        return SubMetrics(hasQuota: hasQuota, used: used, total: total, percent: pct,
                          daysLeft: days, health: health, expireDate: expireDate)
    }
}

// MARK: - Route rules (port of RuleEntity, simplified)

enum RuleOutbound: String, Codable, CaseIterable { case proxy, bypass, block }

struct RouteRule: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var enabled: Bool = true
    var domains: String = ""        // one per line: domain:/full:/keyword:/regex: or plain suffix
    var ip: String = ""             // CIDR per line
    var port: String = ""           // "80,443,1000-2000"
    var network: String = ""        // "", tcp, udp
    var protocols: String = ""      // sniffed protocols: http, tls, quic...
    var ruleSets: String = ""       // geosite-xx / geoip-xx
    var outbound: RuleOutbound = .proxy
    var userOrder: Int = 0
}

func formatBytes(_ b: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .binary
    return f.string(fromByteCount: b)
}
