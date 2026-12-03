import SwiftUI
import UIKit
import WebKit

/// La pagina del lettore in una WKWebView, con lo stesso ponte "Android.*" dell'app Android:
/// cosi' index.html del Raspberry funziona senza modifiche.
@MainActor
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let webView: WKWebView
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .default()                 // cookie di accesso ricordati
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: conf)
        super.init()
        conf.userContentController.add(WeakHandler(self), name: "lettore")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = Theme.bgUI
        webView.scrollView.backgroundColor = Theme.bgUI
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
    }

    @objc private func pullToRefresh(_ r: UIRefreshControl) {
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { r.endRefreshing() }
    }

    /// Oggetto "Android" iniettato prima di ogni script della pagina.
    private static func bridgeScript(pin: String) -> WKUserScript {
        let pinJSON = (try? String(data: JSONSerialization.data(withJSONObject: [pin]), encoding: .utf8)) ?? "[\"1234\"]"
        let js = """
        (function () {
          var pin = \(pinJSON)[0];
          function post(fn, args) {
            try { window.webkit.messageHandlers.lettore.postMessage({ fn: fn, args: args }); } catch (e) {}
          }
          window.Android = {
            getPin: function () { return pin; },
            savePin: function (p) { pin = String(p); post('savePin', [String(p)]); },
            setRemote: function (u) { post('setRemote', [String(u)]); },
            setInfo: function (id, name) { post('setInfo', [String(id == null ? '' : id), String(name == null ? '' : name)]); },
            showDevices: function () { post('showDevices', []); },
            changeServer: function () { post('changeServer', []); },
            wifiChanging: function (ssid) { post('wifiChanging', [String(ssid == null ? '' : ssid)]); }
          };
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    func updateBridge(pin: String) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        ucc.addUserScript(Self.bridgeScript(pin: pin))
    }

    func load(_ url: String, pin: String) {
        updateBridge(pin: pin)
        guard let u = URL(string: url) else { return }
        webView.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
    }

    func clearCookies(then done: @escaping @MainActor () -> Void) {
        WKWebsiteDataStore.default().removeData(ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: .distantPast) {
            done()
        }
    }

    // ------------------------------------------------------------------ messaggi dalla pagina

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let fn = body["fn"] as? String else { return }
        let args = (body["args"] as? [Any] ?? []).map { "\($0)" }
        model?.bridge(fn, args)
    }

    // ------------------------------------------------------------------ navigazione

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { decisionHandler(.allow); return }
        if scheme == "http" || scheme == "https" {
            if model?.isCurrentHost(url.host) == true || action.targetFrame?.isMainFrame == false {
                decisionHandler(.allow); return
            }
            UIApplication.shared.open(url)          // i link esterni (es. login Tailscale) si aprono in Safari
            decisionHandler(.cancel); return
        }
        if ["about", "blob", "data"].contains(scheme) { decisionHandler(.allow); return }
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && e.code == 102 { return }      // caricamento interrotto
        model?.webFailed()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // link con target="_blank" (es. "Accedi" di Tailscale): Safari
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }

    // ------------------------------------------------------------------ alert / confirm / prompt della pagina

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !present(a) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Annulla", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if !present(a) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { f in f.text = defaultText; f.clearButtonMode = .whileEditing; f.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Annulla", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { [weak a] _ in completionHandler(a?.textFields?.first?.text ?? "") })
        if !present(a) { completionHandler(nil) }
    }

    private func present(_ vc: UIViewController) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else { return false }
        while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
        return true
    }
}

/// Evita che la WKUserContentController trattenga per sempre il WebController.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}

/// Mette la WKWebView (sempre la stessa) dentro SwiftUI.
struct WebContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.bgUI
        webView.removeFromSuperview()
        webView.frame = box.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(webView)
        return box
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            webView.removeFromSuperview()
            webView.frame = uiView.bounds
            uiView.addSubview(webView)
        }
    }
}
