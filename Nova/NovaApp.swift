// Nova, nackt: zeigt Nova-Web im Vollbild. Die Adresse kommt beim Bauen aus einem GitHub-Secret (nie im Repo).
import SwiftUI
import WebKit

private let grund = UIColor(red: 0.043, green: 0.039, blue: 0.051, alpha: 1)

@main
struct NovaApp: App {
    var body: some Scene {
        WindowGroup {
            NovaWeb()
                .ignoresSafeArea()
                .background(Color(grund))
                .preferredColorScheme(.dark)
        }
    }
}

struct NovaWeb: UIViewRepresentable {
    func makeCoordinator() -> Lotse { Lotse() }

    func makeUIView(context: Context) -> WKWebView {
        let einstellung = WKWebViewConfiguration()
        einstellung.websiteDataStore = .default()
        einstellung.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: einstellung)
        web.isOpaque = false
        web.backgroundColor = grund
        web.scrollView.backgroundColor = grund
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = true
        web.allowsLinkPreview = false                   // kein Vorschau-Fenster beim langen Drücken
        web.scrollView.bounces = false                  // die Seite selbst lässt sich nie wegziehen
        web.scrollView.alwaysBounceVertical = false
        web.scrollView.showsVerticalScrollIndicator = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        context.coordinator.lade()
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Lotse.wiederDa),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

final class Lotse: NSObject, WKNavigationDelegate {
    weak var web: WKWebView?
    private var gestoert = false

    var adresse: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "NovaURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    func lade() {
        guard let u = adresse else { zeigeHinweis("In dieser Fassung fehlt die Adresse von Nova."); return }
        gestoert = false
        web?.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
    }

    @objc func wiederDa() {
        if gestoert { lade() }                      // nach „nicht erreichbar“ beim Zurückkommen neu versuchen
    }

    // Links zu fremden Adressen öffnen in Safari, Nova selbst bleibt in der App
    func webView(_ webView: WKWebView, decidePolicyFor aktion: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = aktion.request.url, u.scheme == "nova" { lade(); decisionHandler(.cancel); return }
        if let u = aktion.request.url, let eigen = adresse?.host, let host = u.host, host != eigen,
           aktion.navigationType == .linkActivated {
            UIApplication.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        zeigeHinweis("Nova ist gerade nicht erreichbar. Ist Tailscale auf diesem Gerät verbunden?")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        zeigeHinweis("Die Verbindung zu Nova ist abgerissen.")
    }

    private func zeigeHinweis(_ text: String) {
        gestoert = true
        let html = """
        <!doctype html><html lang="de"><head><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <style>body{margin:0;height:100vh;display:grid;place-items:center;background:#0b0a0d;color:#f3eee7;font:17px -apple-system,sans-serif;text-align:center}
        h1{font:italic 300 44px Georgia,serif;margin:0 0 12px}p{color:#aaa49c;max-width:22em;margin:0 auto 26px;line-height:1.45}
        a{display:inline-block;padding:14px 26px;border-radius:999px;background:#f3eee7;color:#141216;text-decoration:none;font-weight:600}</style></head>
        <body><div><h1>Nova</h1><p>\(text)</p><a href="nova://neu">Erneut versuchen</a></div></body></html>
        """
        web?.loadHTMLString(html, baseURL: nil)
    }
}
