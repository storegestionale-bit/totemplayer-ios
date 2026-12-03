import Foundation
import NetworkExtension

/// Risposta di GET /api/hello: chi e' il Raspberry (codice e nome). Vuota per le versioni vecchie.
struct Hello {
    var id: String = ""
    var name: String = ""
}

/// Tutto quello che serve per trovare un lettore: /api/hello, ricerca nella rete, Wi-Fi "Lettore".
enum Rete {
    static let port = 8080
    static let hotspotSSID = "Lettore"
    static let hotspotURL = "http://10.42.0.1:\(port)"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 5
        c.timeoutIntervalForResource = 8
        c.waitsForConnectivity = false
        c.httpMaximumConnectionsPerHost = 2
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Chiede al Raspberry chi e'. nil se a quell'indirizzo non c'e' un lettore.
    static func hello(_ base: String, timeout: TimeInterval) async -> Hello? {
        guard let url = URL(string: base + "/api/hello") else { return nil }
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return nil }
            if http.statusCode == 200 {
                guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (o["app"] as? String) == "Lettore Raspberry" else { return nil }
                return Hello(id: text(o["id"]), name: text(o["name"]))
            }
            if http.statusCode == 401 || http.statusCode == 404 {      // versione vecchia del lettore
                return await isPlayer(base, timeout: timeout) ? Hello() : nil
            }
            return nil
        } catch {
            return nil
        }
    }

    private static func text(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let v = v, !(v is NSNull) { return "\(v)" }
        return ""
    }

    private static func isPlayer(_ base: String, timeout: TimeInterval) async -> Bool {
        guard let url = URL(string: base + "/static/manifest.json") else { return false }
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        guard let r = try? await session.data(for: req),
              (r.1 as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return String(decoding: r.0.prefix(65536), as: UTF8.self).contains("Lettore Raspberry")
    }

    /// Cerca i lettori su tutti gli indirizzi della rete Wi-Fi (es. 192.168.1.1-254).
    static func scan() async -> [(url: String, hello: Hello)] {
        guard let prefix = localPrefix() else { return [] }
        let urls = (1...254).map { "http://\(prefix)\($0):\(port)" }
        var found: [(url: String, hello: Hello)] = []
        await withTaskGroup(of: (String, Hello?).self) { group in
            var next = 0
            while next < min(48, urls.count) {
                let u = urls[next]; next += 1
                group.addTask { (u, await Rete.hello(u, timeout: 0.8)) }
            }
            for await (u, h) in group {
                if let h { found.append((url: u, hello: h)) }
                if next < urls.count {
                    let n = urls[next]; next += 1
                    group.addTask { (n, await Rete.hello(n, timeout: 0.8)) }
                }
            }
        }
        return found.sorted { $0.url.localizedStandardCompare($1.url) == .orderedAscending }
    }

    /// Indirizzo del Wi-Fi dell'iPhone senza l'ultimo numero (es. "192.168.1.").
    static func localPrefix() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var result: String?
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let ifa = cur.pointee
            p = ifa.ifa_next
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name == "en0" else { continue }                    // en0 = Wi-Fi
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: host)
                if !ip.hasPrefix("127."), !ip.hasPrefix("169.254."), let dot = ip.lastIndex(of: ".") {
                    result = String(ip[...dot])
                    break
                }
            }
        }
        return result
    }

    // ------------------------------------------------------------------ Wi-Fi "Lettore"

    /// Collega l'iPhone al Wi-Fi "Lettore" del Raspberry (password: lettore + PIN). nil = riuscito.
    static func joinHotspot(pin: String) async -> Error? {
        let conf = NEHotspotConfiguration(ssid: hotspotSSID, passphrase: "lettore" + pin, isWEP: false)
        conf.joinOnce = true
        return await withCheckedContinuation { (k: CheckedContinuation<Error?, Never>) in
            NEHotspotConfigurationManager.shared.apply(conf) { error in
                if let e = error as NSError?, e.domain == NEHotspotConfigurationErrorDomain,
                   e.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                    k.resume(returning: nil)
                } else {
                    k.resume(returning: error)
                }
            }
        }
    }

    static func leaveHotspot() {
        NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: hotspotSSID)
    }

    static func isUserDenied(_ e: Error) -> Bool {
        let n = e as NSError
        return n.domain == NEHotspotConfigurationErrorDomain && n.code == NEHotspotConfigurationError.userDenied.rawValue
    }

    /// Indirizzo scritto a mano -> "http://host:8080". nil se non valido.
    static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let u = URLComponents(string: s), let host = u.host, !host.isEmpty, let scheme = u.scheme else { return nil }
        if u.port == nil { return "\(scheme)://\(host):\(port)" }
        return s
    }
}
