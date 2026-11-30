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
        web.uiDelegate = context.coordinator                // Links mit target=_blank (Karten, Quellen) außen öffnen
        web.ohneTastaturLeiste()                            // keine iOS-Leiste mit Pfeilen und Haken über der Tastatur
        context.coordinator.web = web
        context.coordinator.vorhang = Ladevorhang(in: web)
        context.coordinator.lade()
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Lotse.wiederDa),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

/// Ladebildschirm: das kursive N mit leise atmendem Licht, bis Nova-Web geladen ist (statt Schwarz bei schlechtem Netz).
final class Ladevorhang {
    let ansicht = UIView()
    private let schein = UIView()
    init(in eltern: UIView) {
        ansicht.backgroundColor = grund
        ansicht.translatesAutoresizingMaskIntoConstraints = false
        eltern.addSubview(ansicht)
        NSLayoutConstraint.activate([ansicht.leadingAnchor.constraint(equalTo: eltern.leadingAnchor),
                                     ansicht.trailingAnchor.constraint(equalTo: eltern.trailingAnchor),
                                     ansicht.topAnchor.constraint(equalTo: eltern.topAnchor),
                                     ansicht.bottomAnchor.constraint(equalTo: eltern.bottomAnchor)])
        schein.backgroundColor = UIColor(white: 0.85, alpha: 0.10)
        schein.layer.cornerRadius = 90
        schein.translatesAutoresizingMaskIntoConstraints = false
        ansicht.addSubview(schein)
        let n = UILabel()
        let basis = UIFont.systemFont(ofSize: 64, weight: .light)
        let serif = basis.fontDescriptor.withDesign(.serif)?.withSymbolicTraits(.traitItalic) ?? basis.fontDescriptor
        n.font = UIFont(descriptor: serif, size: 64)
        n.text = "N"
        n.textColor = UIColor(red: 0.95, green: 0.93, blue: 0.91, alpha: 1)
        n.translatesAutoresizingMaskIntoConstraints = false
        ansicht.addSubview(n)
        let wort = UILabel()
        wort.text = "Nova"
        wort.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        wort.textColor = UIColor(white: 0.6, alpha: 1)
        wort.translatesAutoresizingMaskIntoConstraints = false
        ansicht.addSubview(wort)
        NSLayoutConstraint.activate([n.centerXAnchor.constraint(equalTo: ansicht.centerXAnchor),
                                     n.centerYAnchor.constraint(equalTo: ansicht.centerYAnchor, constant: -20),
                                     schein.centerXAnchor.constraint(equalTo: n.centerXAnchor),
                                     schein.centerYAnchor.constraint(equalTo: n.centerYAnchor),
                                     schein.widthAnchor.constraint(equalToConstant: 180),
                                     schein.heightAnchor.constraint(equalToConstant: 180),
                                     wort.centerXAnchor.constraint(equalTo: ansicht.centerXAnchor),
                                     wort.topAnchor.constraint(equalTo: n.bottomAnchor, constant: 18)])
        atme()
    }
    private func atme() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        schein.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        schein.alpha = 0.4
        UIView.animate(withDuration: 1.6, delay: 0, options: [.autoreverse, .repeat, .curveEaseInOut]) {
            self.schein.transform = .identity
            self.schein.alpha = 1
        }
    }
    func zeige() { ansicht.alpha = 1; ansicht.isHidden = false; ansicht.superview?.bringSubviewToFront(ansicht) }
    func weg() {
        UIView.animate(withDuration: 0.45, delay: 0.05, options: .curveEaseOut, animations: { self.ansicht.alpha = 0 }) { _ in
            self.ansicht.isHidden = true
        }
    }
}

extension WKWebView {
    /// Blendet die Formular-Leiste (Pfeile und Haken) über der Tastatur aus.
    func ohneTastaturLeiste() {
        guard let inhalt = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let basis = object_getClass(inhalt) else { return }
        let name = "\(basis)_OhneLeiste"
        var klasse: AnyClass? = NSClassFromString(name)
        if klasse == nil, let neu = objc_allocateClassPair(basis, name, 0) {
            let block: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            class_addMethod(neu, #selector(getter: UIResponder.inputAccessoryView), imp_implementationWithBlock(block), "@@:")
            objc_registerClassPair(neu)
            klasse = neu
        }
        if let k = klasse { object_setClass(inhalt, k) }
    }
}

final class Lotse: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var web: WKWebView?
    var vorhang: Ladevorhang?
    private var gestoert = false

    var adresse: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "NovaURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    func lade() {
        guard let u = adresse else { zeigeHinweis("In dieser Fassung fehlt die Adresse von Nova."); return }
        gestoert = false
        vorhang?.zeige()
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        vorhang?.weg()
    }

    // target=_blank: Apple Karten, Quellen usw. außerhalb öffnen
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for aktion: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = aktion.request.url, u.scheme == "https" { UIApplication.shared.open(u) }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        zeigeHinweis("Nova ist gerade nicht erreichbar. Ist Tailscale auf diesem Gerät verbunden?")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        zeigeHinweis("Die Verbindung zu Nova ist abgerissen.")
    }

    private func zeigeHinweis(_ text: String) {
        gestoert = true
        vorhang?.weg()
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
