import SwiftUI
import UIKit

enum Theme {
    static let bg = Color(red: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255)
    static let bgUI = UIColor(red: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 1)
    static let card = Color(red: 0x1E / 255, green: 0x29 / 255, blue: 0x3B / 255)
    static let txt = Color(red: 0xF1 / 255, green: 0xF5 / 255, blue: 0xF9 / 255)
    static let muted = Color(red: 0x94 / 255, green: 0xA3 / 255, blue: 0xB8 / 255)
    static let acc = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let ok = Color(red: 0x4A / 255, green: 0xDE / 255, blue: 0x80 / 255)
    static let red = Color(red: 0xF8 / 255, green: 0x71 / 255, blue: 0x71 / 255)
}

struct RootView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.bg.ignoresSafeArea()
            content.id(m.token)
            if let t = m.toast {
                Text(t)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.txt)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.bottom, 40)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: m.toast)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var content: some View {
        switch m.screen {
        case .message(let s): MessageView(text: s)
        case .setup(let edit, let error): SetupView(edit: edit, error: error)
        case .devices: DevicesView()
        case .offline: OfflineView()
        case .wifiWait(let ssid): WifiWaitView(ssid: ssid)
        case .web: WebContainer(webView: m.web.webView).ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

// ------------------------------------------------------------------ pezzi grafici

struct BigButton: View {
    let title: String
    var primary = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundColor(primary ? Theme.bg : Theme.acc)
                .background(primary ? Theme.acc : Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

struct Page<Content: View>: View {
    var centered = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .padding(.horizontal, 24).padding(.vertical, 32)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity, minHeight: centered ? g.size.height : nil, alignment: centered ? .center : .top)
            }
        }
    }
}

private func title(_ s: String, _ size: CGFloat = 28) -> some View {
    Text(s).font(.system(size: size, weight: .bold)).foregroundColor(Theme.txt).fixedSize(horizontal: false, vertical: true)
}

private func note(_ s: String, _ size: CGFloat = 15, _ color: Color = Theme.muted) -> some View {
    Text(s).font(.system(size: size)).foregroundColor(color).fixedSize(horizontal: false, vertical: true)
}

private struct Field: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 20))
            .foregroundColor(Theme.txt)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// ------------------------------------------------------------------ schermate

struct MessageView: View {
    let text: String
    var body: some View {
        Page(centered: true) {
            HStack { Spacer(); ProgressView().tint(Theme.acc).scaleEffect(1.3); Spacer() }
            note(text, 18, Theme.txt).frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
    }
}

/// Aggiunge un lettore (edit == nil) o cambia PIN/indirizzo di uno esistente.
struct SetupView: View {
    @EnvironmentObject var m: AppModel
    let edit: Dev?
    let error: String?
    @State private var pin = ""
    @State private var address = ""
    @State private var status = ""
    @State private var ready = false

    var body: some View {
        Page {
            title(edit?.name ?? (m.hasDevs ? "Aggiungi un lettore" : "TotemPlayer"), 30)
            note("Inserisci il PIN del lettore (quello scelto quando hai preparato la scheda SD).", 16)
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .modifier(Field())
            BigButton(title: edit == nil ? "Cerca il lettore" : "Salva e collegati") {
                hideKeyboard()
                if let e = m.setupGo(edit: edit, pin: pin, address: address) { status = e }
            }
            note("Tieni il telefono vicino al lettore oppure sulla sua stessa rete Wi-Fi.\n\nIndirizzo manuale (facoltativo, di solito non serve):", 14)
            TextField("es. 192.168.1.50", text: $address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .modifier(Field())
            if !status.isEmpty { note(status, 15, Theme.red) }
            if m.hasDevs && (edit == nil || m.devCount > 1) {
                BigButton(title: "Torna ai miei lettori", primary: false) { m.showDevices() }
            }
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            pin = edit?.pin ?? "1234"
            address = edit?.home ?? ""
            status = error ?? ""
        }
    }
}

/// Elenco dei lettori: si tocca quello da gestire.
struct DevicesView: View {
    @EnvironmentObject var m: AppModel
    @State private var toRemove: Dev?

    var body: some View {
        Page {
            title("I miei lettori")
            note("Tocca un lettore per gestirne i video. Tieni premuto per cambiare PIN o toglierlo.\nIl nome si cambia dentro il lettore, con ✎.")
            ForEach(m.knownDevs) { d in
                Button { m.connect(d) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(d.name + (m.isCurrent(d) ? "  ·  ultimo usato" : ""))
                            .font(.system(size: 19, weight: .bold)).foregroundColor(Theme.txt)
                        let r = m.reach[d.id]
                        Text(r?.text ?? "verifico…").font(.system(size: 14)).foregroundColor(r?.ok == true ? Theme.ok : Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 14)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button { m.showSetup(d, nil) } label: { Label("Cambia PIN o indirizzo", systemImage: "key") }
                    Button(role: .destructive) { toRemove = d } label: { Label("Togli dall'elenco", systemImage: "trash") }
                }
            }
            BigButton(title: "＋ Aggiungi un lettore") { m.showSetup(nil, nil) }
        }
        .alert("Togliere «\(toRemove?.name ?? "")» dall'elenco dell'app?",
               isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } })) {
            Button("Togli", role: .destructive) { if let d = toRemove { m.removeDev(d) } }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Il lettore e i suoi video non vengono toccati.")
        }
    }
}

struct OfflineView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        let d = m.offlineDev
        let isNew = d == nil || !(d!.known)
        let pin = d?.pin ?? "1234"
        Page(centered: true) {
            title(isNew ? "Lettore non trovato" : "«\(d!.name)» non trovato", 24)
            note("• Controlla che il Raspberry sia acceso (dopo l'accensione serve circa 1 minuto).\n\n"
                 + "• Vicino al Raspberry: se non trova un Wi-Fi conosciuto crea la rete \"\(Rete.hotspotSSID)\" (password: lettore\(pin)). "
                 + "Puoi anche collegarti a mano da Impostazioni › Wi-Fi.\n\n"
                 + "• Stessa rete: collega il telefono allo stesso Wi-Fi del lettore. Se l'iPhone lo chiede, consenti l'accesso alla rete locale "
                 + "(Impostazioni › Privacy › Rete locale › TotemPlayer).\n\n"
                 + "• Da lontano: tieni accesa l'app Tailscale.", 16)
            BigButton(title: "Riprova") { m.retry() }
            if m.hasDevs { BigButton(title: "I miei lettori", primary: false) { m.showDevices() } }
            BigButton(title: "Cambia PIN o indirizzo", primary: false) { m.changeFromOffline() }
        }
    }
}

/// Il lettore sta passando a un altro Wi-Fi: aspetta e poi lo cerca di nuovo.
struct WifiWaitView: View {
    @EnvironmentObject var m: AppModel
    let ssid: String

    var body: some View {
        Page(centered: true) {
            title("📶 «\(m.offlineDev?.name ?? "Lettore")» si sta collegando a «\(ssid)»", 22)
            note("Per circa un minuto il lettore non è raggiungibile.\n\n"
                 + "• Se sei vicino al lettore, collega anche il telefono a «\(ssid)»: l'app lo ritrova da sola.\n\n"
                 + "• Se la password era sbagliata, il lettore torna alla rete di prima e l'app te lo dice.\n\n"
                 + "• Per raggiungerlo da lontano attiva «Fuori casa» quando lo ritrovi.", 16)
            Text("Lo cerco tra \(m.countdown) secondi…").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.acc)
            BigButton(title: "Cerca adesso") { m.searchNow() }
        }
    }
}

private func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
