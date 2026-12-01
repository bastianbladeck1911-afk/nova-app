// Nova, nackt: zeigt Nova-Web im Vollbild. Die Adresse kommt beim Bauen aus einem GitHub-Secret (nie im Repo).
import SwiftUI
import WebKit

private let grund = UIColor(red: 0.043, green: 0.039, blue: 0.051, alpha: 1)

@main
struct NovaApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let e = Entwurf.aktiv {                        // Gestaltungsentwürfe (nur Debug-Bau im Simulator)
                if #available(iOS 26.0, *) { EntwurfHuelle(art: e) } else { Text("Entwurf braucht iOS 26") }
            } else { haupt }
            #else
            haupt
            #endif
        }
    }

    private var haupt: some View {
        NovaWeb()
            .ignoresSafeArea()
            .background(Color(grund))
            .preferredColorScheme(.dark)
    }
}

struct NovaWeb: UIViewRepresentable {
    func makeCoordinator() -> Lotse { Lotse() }

    func makeUIView(context: Context) -> WKWebView {
        let einstellung = WKWebViewConfiguration()
        einstellung.websiteDataStore = .default()
        einstellung.allowsInlineMediaPlayback = true
        einstellung.userContentController.add(context.coordinator.zugriff, name: "nova")   // Brücke für iPhone-Funktionen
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
        context.coordinator.zugriff.web = web
        context.coordinator.zugriff.adresse = context.coordinator.adresse
        context.coordinator.vorhang = Ladevorhang(in: web)
        context.coordinator.lade()
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Lotse.wiederDa),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

/// Ladebildschirm: dunkler Grund mit weichem Licht von oben und dem Schriftzug „Nova“, über den ein Lichtschimmer gleitet.
/// Sieht aus wie der Anfang von Nova-Web, damit der Übergang nicht springt.
final class Ladevorhang {
    let ansicht = UIView()
    private let licht = CAGradientLayer()
    private let wort = UILabel()
    private let hell = UILabel()
    private let glanz = CAGradientLayer()

    init(in eltern: UIView) {
        ansicht.backgroundColor = grund
        ansicht.translatesAutoresizingMaskIntoConstraints = false
        eltern.addSubview(ansicht)
        NSLayoutConstraint.activate([ansicht.leadingAnchor.constraint(equalTo: eltern.leadingAnchor),
                                     ansicht.trailingAnchor.constraint(equalTo: eltern.trailingAnchor),
                                     ansicht.topAnchor.constraint(equalTo: eltern.topAnchor),
                                     ansicht.bottomAnchor.constraint(equalTo: eltern.bottomAnchor)])
        licht.type = .radial
        licht.colors = [UIColor(white: 0.9, alpha: 0.13).cgColor, UIColor(white: 0.9, alpha: 0).cgColor]
        licht.startPoint = CGPoint(x: 0.5, y: -0.08)
        licht.endPoint = CGPoint(x: 1.25, y: 0.5)
        ansicht.layer.addSublayer(licht)

        let basis = UIFont.systemFont(ofSize: 46, weight: .light)
        let serif = basis.fontDescriptor.withDesign(.serif)?.withSymbolicTraits(.traitItalic) ?? basis.fontDescriptor
        for (l, farbe) in [(wort, UIColor(red: 0.95, green: 0.93, blue: 0.91, alpha: 0.42)), (hell, UIColor(red: 0.97, green: 0.95, blue: 0.93, alpha: 1))] {
            l.text = "Nova"
            l.font = UIFont(descriptor: serif, size: 46)
            l.textColor = farbe
            l.textAlignment = .center                    // volle Breite: die kursive Schrift wird nie abgeschnitten
            l.translatesAutoresizingMaskIntoConstraints = false
            ansicht.addSubview(l)
            NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: ansicht.leadingAnchor),
                                         l.trailingAnchor.constraint(equalTo: ansicht.trailingAnchor),
                                         l.centerYAnchor.constraint(equalTo: ansicht.centerYAnchor, constant: -24),
                                         l.heightAnchor.constraint(equalToConstant: 80)])
        }
        glanz.startPoint = CGPoint(x: 0, y: 0.5)
        glanz.endPoint = CGPoint(x: 1, y: 0.5)
        glanz.colors = [UIColor.clear.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        glanz.locations = [0, 0.1, 0.2]
        hell.layer.mask = glanz
        DispatchQueue.main.async { self.ordne(); self.schimmere() }
    }

    private func ordne() {
        ansicht.layoutIfNeeded()
        licht.frame = ansicht.bounds
        glanz.frame = hell.bounds
    }

    private func schimmere() {
        guard !UIAccessibility.isReduceMotionEnabled else { hell.isHidden = true; wort.textColor = UIColor(red: 0.95, green: 0.93, blue: 0.91, alpha: 0.9); return }
        let a = CABasicAnimation(keyPath: "locations")
        a.fromValue = [0.15, 0.3, 0.45]
        a.toValue = [0.55, 0.7, 0.85]
        a.duration = 1.8
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        a.repeatCount = .infinity
        glanz.add(a, forKey: "glanz")
    }

    func zeige() {
        ansicht.layer.removeAllAnimations()
        ansicht.alpha = 1; ansicht.isHidden = false; ansicht.transform = .identity
        ansicht.superview?.bringSubviewToFront(ansicht)
        ordne(); schimmere()
    }

    func weg() {
        UIView.animate(withDuration: 0.55, delay: 0.05, options: .curveEaseOut, animations: {
            self.ansicht.alpha = 0
            self.wort.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
            self.hell.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        }) { _ in
            self.ansicht.isHidden = true
            self.wort.transform = .identity; self.hell.transform = .identity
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
    let zugriff = Zugriff()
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
        if gestoert { lade() } else { Task { await zugriff.melde() } }   // sonst Termine, Erinnerungen, Ort auffrischen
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
        if !gestoert { Task { await zugriff.melde() } }
    }

    // Kamera und Mikrofon für Nova-Web (z. B. Foto oder Sprache): iOS fragt selbst, die App reicht nur weiter
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let a = adresse
        let gleich = origin.protocol == a?.scheme && origin.host == a?.host && (origin.port == (a?.port ?? 0) || (a?.port == nil && (origin.port == 0 || origin.port == 443)))
        decisionHandler(gleich ? .grant : .deny)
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
