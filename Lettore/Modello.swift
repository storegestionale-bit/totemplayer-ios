import Foundation
import SwiftUI
import WebKit

/// Un lettore memorizzato nell'app.
final class Dev: Identifiable {
    var id: String
    var name: String
    var pin: String
    var home: String?
    var remote: String?

    init(id: String, name: String, pin: String, home: String? = nil, remote: String? = nil) {
        self.id = id; self.name = name; self.pin = pin; self.home = home; self.remote = remote
    }

    var known: Bool { !id.isEmpty && !id.hasPrefix("new-") }
    /// nome fisso del lettore in Tailscale
    var tsUrl: String? { known ? "http://lettore-\(id):\(Rete.port)" : nil }
    var candidates: [String?] { [home, remote, tsUrl] }
}

private struct DevData: Codable {
    var id: String
    var name: String
    var pin: String
    var home: String?
    var remote: String?
}

enum Screen {
    case message(String)
    case setup(edit: Dev?, error: String?)
    case devices
    case offline
    case wifiWait(ssid: String)
    case web
}

/// App "Lettore": gestisce uno o piu' Raspberry e si collega da sola a quello scelto.
/// Ordine: indirizzo di casa -> accesso remoto (Tailscale) -> rete del lettore -> ricerca nella rete -> Wi-Fi "Lettore".
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var screen: Screen = .message("")
    /// cambia a ogni schermata: ferma i lavori della precedente
    @Published private(set) var token = 0
    @Published var toast: String?
    @Published var reach: [String: (text: String, ok: Bool)] = [:]
    @Published var countdown = 0

    private(set) var devs: [Dev] = []
    private(set) var cur: Dev?
    private(set) var currentUrl: String?
    private var joinedHotspot = false
    private let defaults = UserDefaults.standard
    private static let wifiWait = 60

    lazy var web: WebController = WebController(model: self)

    init() {
        loadDevs()
        if devs.isEmpty { showSetup(nil, nil) }
        else if devs.count == 1 { connect(devs[0]) }
        else { showDevices() }
    }

    // ------------------------------------------------------------------ elenco lettori

    private func loadDevs() {
        devs.removeAll()
        if let s = defaults.string(forKey: "devices"), let data = s.data(using: .utf8),
           let list = try? JSONDecoder().decode([DevData].self, from: data) {
            for o in list {
                let d = Dev(id: o.id, name: o.name, pin: o.pin.isEmpty ? "1234" : o.pin, home: o.home, remote: o.remote)
                if d.known { devs.append(d) }
            }
        }
        cur = byId(defaults.string(forKey: "current"))
        if cur == nil { cur = devs.first }
    }

    func saveDevs() {
        let list = devs.filter { $0.known }      // i lettori non ancora trovati non si salvano
            .map { DevData(id: $0.id, name: $0.name, pin: $0.pin, home: $0.home, remote: $0.remote) }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(String(decoding: data, as: UTF8.self), forKey: "devices")
        }
        if let c = cur, c.known { defaults.set(c.id, forKey: "current") } else { defaults.removeObject(forKey: "current") }
    }

    private func byId(_ id: String?) -> Dev? {
        guard let id else { return nil }
        return devs.first { $0.id == id }
    }

    private func knownIds() -> Set<String> { Set(devs.filter { $0.known }.map { $0.id }) }

    private func remove(_ d: Dev) { devs.removeAll { $0 === d } }

    private static func isLan(_ url: String?) -> Bool {
        guard let url else { return false }
        return url != Rete.hotspotURL && !url.contains("//100.") && !url.contains("//lettore-")
    }

    /// Collega l'identita' risposta dal Raspberry al lettore giusto dell'elenco (o ne aggiunge uno).
    @discardableResult
    private func adopt(_ h: Hello?, _ url: String?) -> Dev {
        let hid = h?.id ?? "", hname = h?.name ?? ""
        var d: Dev
        var created: Dev?
        if let c = cur { d = c } else {
            d = Dev(id: "", name: "Lettore", pin: "1234"); devs.append(d); created = d
        }
        if !hid.isEmpty {
            if let other = byId(hid) {
                if other !== d {
                    if let c = cur, !c.known { remove(c) }
                    if let x = created { remove(x) }
                    d = other
                }
            } else {
                if let c = cur, c.known {                 // un lettore nuovo, non ancora in elenco
                    d = Dev(id: "", name: "Lettore", pin: c.pin); devs.append(d)
                }
                d.id = hid
            }
        }
        if !hname.isEmpty { d.name = hname }
        if Self.isLan(url) { d.home = url }
        cur = d
        saveDevs()
        return d
    }

    // ------------------------------------------------------------------ ponte con la pagina web

    func pinForPage() -> String { cur?.pin ?? "1234" }

    func bridge(_ fn: String, _ args: [String]) {
        switch fn {
        case "savePin":
            if let c = cur, let p = args.first, !p.isEmpty { c.pin = p; saveDevs(); web.updateBridge(pin: p) }
        case "setRemote":
            if let c = cur, let u = args.first, u.hasPrefix("http") { c.remote = u; saveDevs() }
        case "setInfo":
            adopt(Hello(id: args.count > 0 ? args[0] : "", name: args.count > 1 ? args[1] : ""), currentUrl)
        case "showDevices", "changeServer":
            showDevices()
        case "wifiChanging":
            showWifiWait(args.first ?? "")
        default:
            break
        }
    }

    /// La pagina non si e' caricata (lettore spento o rete cambiata).
    func webFailed() {
        if currentUrl != nil, case .web = screen { showOffline() }
    }

    func isCurrentHost(_ host: String?) -> Bool {
        guard let currentUrl, let h = URL(string: currentUrl)?.host else { return false }
        return h == host
    }

    private func showWeb(_ url: String) {
        token += 1
        currentUrl = url
        screen = .web
        web.load(url, pin: pinForPage())
    }

    // ------------------------------------------------------------------ collegamento automatico

    func connect(_ d: Dev) {
        if !devs.contains(where: { $0 === d }) { devs.append(d) }
        cur = d
        saveDevs()
        releaseHotspot()
        showMessage("Collego a «\(d.name)»…")
        let tok = token
        let wantId: String? = d.known ? d.id : nil
        let cands = d.candidates
        let known = knownIds()
        Task {
            var url: String?
            var h: Hello?
            for (i, c) in cands.enumerated() {
                if url != nil { break }
                guard let c else { continue }
                let x = await Rete.hello(c, timeout: i == 0 ? 2.5 : 4)
                if Self.matches(x, wantId) { url = c; h = x }
            }
            if url == nil, let x = await Rete.hello(Rete.hotspotURL, timeout: 1.5) {   // gia' sulla rete "Lettore"
                url = Rete.hotspotURL; h = x
            }
            var lan: [(url: String, hello: Hello)]?
            if url == nil {                                                            // ricerca nella rete locale
                let l = await Rete.scan()
                lan = l
                for e in l {
                    let good = wantId != nil ? wantId == e.hello.id : !known.contains(e.hello.id)
                    if good { url = e.url; h = e.hello; break }
                }
                if url == nil, wantId == nil, let e = l.first { url = e.url; h = e.hello }   // nuovo: anche uno gia' in elenco
            }
            guard tok == self.token else { return }
            if let lan { self.rememberLan(lan) }
            if let url { self.open(url, h) } else { self.joinHotspot() }
        }
    }

    private static func matches(_ h: Hello?, _ wantId: String?) -> Bool {
        guard let h else { return false }
        return wantId == nil || h.id.isEmpty || wantId == h.id
    }

    private func rememberLan(_ lan: [(url: String, hello: Hello)]) {
        for e in lan { if let d = byId(e.hello.id) { d.home = e.url } }
        saveDevs()
    }

    private func open(_ url: String, _ h: Hello?) {
        let before = cur
        let d = adopt(h, url)
        if let b = before, b.known, d !== b { showToast("Qui c'è «\(d.name)»") }
        showWeb(url)
    }

    /// Collega l'iPhone al Wi-Fi "Lettore" creato dal Raspberry (password: lettore + PIN).
    private func joinHotspot() {
        guard let d = cur else { showOffline(); return }
        showMessage("Cerco «\(d.name)» sulla sua rete Wi-Fi \"\(Rete.hotspotSSID)\"…\n\nSe compare una richiesta, tocca Collega.")
        let tok = token
        Task {
            let err = await Rete.joinHotspot(pin: d.pin)
            guard tok == self.token else { return }
            if let err {
                if !Rete.isUserDenied(err) { NSLog("Wi-Fi Lettore: \(err)") }
                self.showOffline(); return
            }
            self.joinedHotspot = true
            var h: Hello?
            for _ in 0..<12 {
                h = await Rete.hello(Rete.hotspotURL, timeout: 1.5)
                if h != nil || tok != self.token { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard tok == self.token else { return }
            if let h { self.open(Rete.hotspotURL, h) } else { self.showOffline() }
        }
    }

    private func releaseHotspot() {
        if joinedHotspot { Rete.leaveHotspot(); joinedHotspot = false }
    }

    // ------------------------------------------------------------------ schermate

    private func setScreen(_ s: Screen) {
        token += 1
        currentUrl = nil
        screen = s
    }

    func showMessage(_ msg: String) { setScreen(.message(msg)) }

    /// Elenco dei lettori: si tocca quello da gestire.
    func showDevices() {
        releaseHotspot()
        setScreen(.devices)
        let tok = token
        reach = [:]
        for d in devs where d.known {
            let cands = d.candidates, id = d.id
            Task {
                var how: String?
                for (i, c) in cands.enumerated() {
                    if how != nil { break }
                    guard let c else { continue }
                    let x = await Rete.hello(c, timeout: 2.5)
                    if Self.matches(x, id) { how = i == 0 ? "nella rete locale" : "da remoto" }
                }
                guard tok == self.token else { return }
                self.reach[id] = how != nil ? ("● raggiungibile \(how!)", true) : ("○ non raggiungibile ora (tocca per cercarlo)", false)
            }
        }
    }

    var knownDevs: [Dev] { devs.filter { $0.known } }
    func isCurrent(_ d: Dev) -> Bool { d === cur }

    func removeDev(_ d: Dev) {
        remove(d)
        if cur === d { cur = devs.first }
        saveDevs()
        if devs.isEmpty { showSetup(nil, nil) } else { showDevices() }
    }

    /// Aggiunge un lettore (edit == nil) o cambia PIN/indirizzo di uno esistente.
    func showSetup(_ edit: Dev?, _ error: String?) {
        releaseHotspot()
        setScreen(.setup(edit: edit, error: error))
    }

    var hasDevs: Bool { !devs.isEmpty }
    var devCount: Int { devs.count }

    /// Tasto "Cerca il lettore": restituisce un errore da mostrare, oppure nil se parte la ricerca.
    func setupGo(edit: Dev?, pin: String, address: String) -> String? {
        let p = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { return "Scrivi il PIN" }
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var url: String?
        if !a.isEmpty {
            url = Rete.normalize(a)
            if url == nil { return "Indirizzo non valido" }
        }
        let d = edit ?? Dev(id: "new-\(Int(Date().timeIntervalSince1970 * 1000))", name: "nuovo lettore", pin: p)
        d.pin = p
        if let url { d.home = url }
        web.clearCookies { [weak self] in self?.connect(d) }   // nuovo accesso con il nuovo PIN
        return nil
    }

    func showOffline() {
        releaseHotspot()
        if let d = cur, !d.known { remove(d) }
        setScreen(.offline)
    }

    var offlineDev: Dev? { cur }

    func retry() { if let d = cur { connect(d) } else { showSetup(nil, nil) } }

    func changeFromOffline() {
        if let d = cur, d.known { showSetup(d, nil) } else { showSetup(nil, nil) }
    }

    /// Il lettore sta passando a un altro Wi-Fi: aspetta e poi lo cerca di nuovo.
    func showWifiWait(_ ssid: String) {
        releaseHotspot()
        setScreen(.wifiWait(ssid: ssid))
        let tok = token
        countdown = Self.wifiWait
        Task {
            while tok == self.token {
                if self.countdown <= 0 { self.searchNow(); return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if tok == self.token { self.countdown -= 1 }
            }
        }
    }

    func searchNow() { if let d = cur { connect(d) } else { showDevices() } }

    func showToast(_ s: String) {
        toast = s
        let t = s
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self.toast == t { self.toast = nil }
        }
    }
}
