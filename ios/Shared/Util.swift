import Foundation

struct ParseError: Error, LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

extension String {
    /// Port of ktx decodeBase64UrlSafe (accepts std + url-safe alphabets, missing padding).
    func decodeBase64UrlSafe() -> String? {
        var s = trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    var unUrlSafe: String { removingPercentEncoding ?? self }

    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }

    func listByLineOrComma() -> [String] {
        split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var isIPAddress: Bool {
        var a4 = in_addr(), a6 = in6_addr()
        let h = trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return inet_pton(AF_INET, h, &a4) == 1 || inet_pton(AF_INET6, h, &a6) == 1
    }
}

/// Minimal URL splitter that tolerates the odd links found in subscriptions
/// (OkHttp-style: scheme://user:pass@host:port/path?query#fragment).
struct ParsedURL {
    var scheme = ""
    var username = ""
    var password = ""
    var host = ""
    var port: Int? = nil
    var path = ""
    var query: [(String, String)] = []
    var fragment = ""

    init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = s.range(of: "://") else { return nil }
        scheme = String(s[s.startIndex..<r.lowerBound]).lowercased()
        s = String(s[r.upperBound...])

        if let h = s.firstIndex(of: "#") {
            fragment = String(s[s.index(after: h)...]).unUrlSafe
            s = String(s[..<h])
        }
        if let q = s.firstIndex(of: "?") {
            let qs = String(s[s.index(after: q)...])
            s = String(s[..<q])
            for pair in qs.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let k = String(kv[0]).replacingOccurrences(of: "+", with: " ").unUrlSafe
                let v = kv.count > 1
                    ? String(kv[1]).replacingOccurrences(of: "+", with: "%20").unUrlSafe : ""
                query.append((k, v))
            }
        }
        var authority = s
        if let slash = s.firstIndex(of: "/") {
            authority = String(s[..<slash])
            path = String(s[slash...])
        }
        if let at = authority.lastIndex(of: "@") {
            let ui = String(authority[..<at])
            authority = String(authority[authority.index(after: at)...])
            if let c = ui.firstIndex(of: ":") {
                username = String(ui[..<c]).unUrlSafe
                password = String(ui[ui.index(after: c)...]).unUrlSafe
            } else {
                username = ui.unUrlSafe
            }
        }
        if authority.hasPrefix("[") {
            guard let e = authority.firstIndex(of: "]") else { return nil }
            host = String(authority[authority.index(after: authority.startIndex)..<e])
            let rest = authority[authority.index(after: e)...]
            if rest.hasPrefix(":") { port = Int(rest.dropFirst()) }
        } else if let c = authority.lastIndex(of: ":") {
            host = String(authority[..<c])
            let p = String(authority[authority.index(after: c)...])
            port = Int(p)
            if port == nil && !p.isEmpty { host = authority } // multi-port like 443,5000-6000 handled by caller
        } else {
            host = authority
        }
    }

    func q(_ key: String) -> String? { query.first(where: { $0.0 == key })?.1 }
}

func jsonString(_ obj: Any) -> String {
    let d = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .prettyPrinted])) ?? Data()
    return String(data: d, encoding: .utf8) ?? "{}"
}
