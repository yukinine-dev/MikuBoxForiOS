import Foundation
import UIKit

struct UpdateResult {
    var changed = 0
    var added: [String] = []
    var updated: [String] = []
    var deleted: [String] = []
    var duplicate: [String] = []
}

/// Port of GroupUpdater.executeUpdate + RawUpdater.doUpdate.
@MainActor
final class SubscriptionUpdater: ObservableObject {
    static let shared = SubscriptionUpdater()

    @Published private(set) var updating: Set<UUID> = []
    static let defaultUserAgent = "MikuBox/1.6.2 sing-box"

    private let store = Store.shared

    // MARK: Update one group

    @discardableResult
    func update(_ groupID: UUID, byUser: Bool = true) async throws -> UpdateResult {
        guard var group = store.groups.first(where: { $0.id == groupID }),
              var sub = group.subscription, group.type == .subscription else {
            throw ParseError("Group type is not subscription")
        }
        guard !updating.contains(groupID) else { return UpdateResult() }
        updating.insert(groupID)
        defer { updating.remove(groupID) }

        var proxies: [ProxyNode]
        if sub.link.hasPrefix("file://") || sub.link.hasPrefix("/") {
            // local file imported through the document picker
            let url = sub.link.hasPrefix("/") ? URL(fileURLWithPath: sub.link) : URL(string: sub.link)!
            let text = try String(contentsOf: url, encoding: .utf8)
            guard let p = SubscriptionParser.parseRaw(text, groupID: groupID, fileName: url.lastPathComponent) else {
                throw ParseError(L10n.noProxiesFound)
            }
            proxies = p
        } else {
            guard let url = URL(string: sub.link.trimmingCharacters(in: .whitespacesAndNewlines)),
                  url.scheme == "http" || url.scheme == "https" else { throw ParseError("Invalid subscription link") }
            var req = URLRequest(url: url, timeoutInterval: 30)
            let ua = sub.customUserAgent.trimmingCharacters(in: .whitespaces)
            req.setValue(ua.isEmpty ? Self.defaultUserAgent : ua, forHTTPHeaderField: "User-Agent")
            if sub.sendHWID {
                let dev = UIDevice.current
                req.setValue(dev.identifierForVendor?.uuidString.lowercased() ?? UUID().uuidString.lowercased(), forHTTPHeaderField: "x-hwid")
                req.setValue("iOS", forHTTPHeaderField: "x-device-os")
                req.setValue(dev.systemVersion, forHTTPHeaderField: "x-ver-os")
                req.setValue(dev.model, forHTTPHeaderField: "x-device-model")
            }
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ParseError("HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)")
            }
            let text = String(decoding: data, as: UTF8.self)
            guard let p = SubscriptionParser.parseRaw(text, groupID: groupID) else {
                throw ParseError(L10n.noProxiesFound)
            }
            proxies = p

            // Headers used by Hub / Inkai-style providers
            sub.subscriptionUserinfo = http.value(forHTTPHeaderField: "Subscription-Userinfo") ?? ""
            if let h = http.value(forHTTPHeaderField: "Profile-Update-Interval"), let hours = Int(h.trimmingCharacters(in: .whitespaces)), hours > 0 {
                sub.providerUpdateIntervalHours = hours
                // honour the provider interval unless the user configured their own
                if !sub.autoUpdate { sub.autoUpdate = true; sub.autoUpdateDelay = max(hours * 60, 15) }
            }
            if let w = http.value(forHTTPHeaderField: "Profile-Web-Page-Url") { sub.webPageURL = w }

            if group.name.hasPrefix("Subscription #") || group.name.isEmpty {
                if let title = Self.remoteName(http) { group.name = title }
            }
        }

        // unique names
        var seen = Set<String>()
        for i in proxies.indices {
            var name = proxies[i].displayName
            var idx = 0
            while seen.contains(name) {
                idx += 1
                name = name.replacingOccurrences(of: " (\(idx - 1))", with: "")
                name = "\(name) (\(idx))"
            }
            proxies[i].name = name
            seen.insert(name)
        }

        var duplicate: [String] = []
        if sub.deduplication {
            var firstSeen: [String: Int] = [:]
            var kept: [ProxyNode] = []
            for p in proxies {
                let k = p.type + p.dedupKey
                if firstSeen[k] != nil { duplicate.append(p.displayName) } else { firstSeen[k] = kept.count; kept.append(p) }
            }
            proxies = kept
        }

        // diff with the existing nodes (by name), keeping the user's custom overrides
        let existing = store.nodes.filter { $0.groupID == groupID }
        let newByName = Dictionary(proxies.map { ($0.displayName, $0) }, uniquingKeysWith: { a, _ in a })
        var result = UpdateResult(duplicate: duplicate)
        var finalNodes: [ProxyNode] = []
        var order = 0
        var existingByName: [String: ProxyNode] = [:]
        for e in existing { existingByName[e.displayName] = e }
        for e in existing where newByName[e.displayName] == nil { result.deleted.append(e.displayName) }

        for p in proxies {
            order += 1
            let name = p.displayName
            if var e = existingByName[name] {
                if e.outboundJSON != p.outboundJSON || e.type != p.type {
                    e.outboundJSON = p.outboundJSON; e.type = p.type; e.server = p.server; e.port = p.port
                    e.isEndpoint = p.isEndpoint
                    result.updated.append(name); result.changed += 1
                }
                e.userOrder = order
                finalNodes.append(e)          // keeps id → selection survives updates
            } else {
                var n = p; n.groupID = groupID; n.userOrder = order
                finalNodes.append(n); result.added.append(name); result.changed += 1
            }
        }
        result.changed += result.deleted.count

        store.nodes.removeAll { $0.groupID == groupID }
        store.nodes.append(contentsOf: finalNodes)
        if let sel = store.selectedNodeID, !store.nodes.contains(where: { $0.id == sel }) {
            store.selectedNodeID = nil
        }

        sub.lastUpdated = Int(Date().timeIntervalSince1970)
        group.subscription = sub
        store.updateGroup(group)
        return result
    }

    // MARK: Auto update (port of GroupUpdater schedule / "Update all")

    func updateAll(byUser: Bool) async {
        for g in store.groups where g.type == .subscription {
            _ = try? await update(g.id, byUser: byUser)
        }
    }

    /// Updates every subscription whose `autoUpdateDelay` has elapsed.
    /// Called on app launch/foreground and from BGAppRefreshTask.
    @discardableResult
    func runDueUpdates(connected: Bool) async -> Int {
        var count = 0
        let now = Int(Date().timeIntervalSince1970)
        for g in store.groups {
            guard g.type == .subscription, let sub = g.subscription, sub.autoUpdate else { continue }
            if sub.updateWhenConnectedOnly && !connected { continue }
            if now - sub.lastUpdated >= max(sub.autoUpdateDelay, 15) * 60 {
                if (try? await update(g.id, byUser: false)) != nil { count += 1 }
            }
        }
        return count
    }

    /// Name from `profile-title` (plain or `base64:`) or `content-disposition` (RawUpdater.decodeFilename).
    static func remoteName(_ http: HTTPURLResponse) -> String? {
        if var t = http.value(forHTTPHeaderField: "profile-title"), !t.isEmpty {
            if t.hasPrefix("base64:"), let d = String(t.dropFirst(7)).decodeBase64UrlSafe() { t = d }
            return t.unUrlSafe
        }
        guard let cd = http.value(forHTTPHeaderField: "content-disposition") else { return nil }
        if let r = cd.range(of: "filename*=") {
            var v = String(cd[r.upperBound...]).components(separatedBy: ";").first ?? ""
            if let q = v.range(of: "''") { v = String(v[q.upperBound...]) }
            let name = v.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).unUrlSafe
            return name.isEmpty ? nil : (name as NSString).deletingPathExtension
        }
        if let r = cd.range(of: "filename=") {
            let v = (String(cd[r.upperBound...]).components(separatedBy: ";").first ?? "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            return v.isEmpty ? nil : (v as NSString).deletingPathExtension
        }
        return nil
    }
}

enum L10n {
    static var noProxiesFound: String { NSLocalizedString("No proxies found in subscription", comment: "") }
}
