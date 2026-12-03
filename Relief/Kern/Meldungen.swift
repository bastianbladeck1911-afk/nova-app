import UIKit
import UserNotifications

/// Meldungen von Nova: Kurzfassung, bei Rückfragen mit Antwort-Knöpfen (auch auf der Uhr).
/// Tippen auf eine Meldung führt direkt zu dem Auftrag, um den es geht.
final class Meldungen: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Meldungen()
    /// Auftrag, zu dem getippt wurde
    var beiTipp: ((String) -> Void)? { didSet { if let wartend, let beiTipp { self.wartend = nil; beiTipp(wartend) } } }
    var beiAntwort: (() -> Void)?
    private var wartend: String?

    func starte() {
        let z = UNUserNotificationCenter.current()
        z.delegate = self
        let ja = UNNotificationAction(identifier: "JA", title: "Ja", options: [])
        let nein = UNNotificationAction(identifier: "NEIN", title: "Nein", options: [.destructive])
        let frei = UNTextInputNotificationAction(identifier: "TEXT", title: "Antworten …", options: [], textInputButtonTitle: "Senden",
                                                 textInputPlaceholder: "Deine Antwort an Nova")
        z.setNotificationCategories([
            UNNotificationCategory(identifier: "FRAGE_JA_NEIN", actions: [ja, nein, frei], intentIdentifiers: []),
            UNNotificationCategory(identifier: "FRAGE", actions: [frei], intentIdentifiers: []),
            UNNotificationCategory(identifier: "NOVA", actions: [], intentIdentifiers: []),
        ])
        guard Verbindung.eingerichtet else { return }
        z.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    /// Marke für Mitteilungen an den Kern melden (der Nova-Dienst verschickt darüber).
    func merke(_ marke: Data, art: String = "apns") {
        let hex = marke.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: "nova.push." + art)
        melde()
    }

    func melde() {
        var push: [String: String] = [:]
        for art in ["apns", "livestart"] {
            if let m = UserDefaults.standard.string(forKey: "nova.push." + art) { push[art] = m }
        }
        guard !push.isEmpty else { return }
        let geraet = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let fassung = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        Task { _ = try? await Verbindung.schicke("geraet", ["geraet": geraet, "app": fassung, "push": push], als: KernOk.self) }
    }

    // Meldung kommt, während die App offen ist: trotzdem zeigen
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        if let f = beiAntwort { DispatchQueue.main.async { f() } }
        return [.banner, .sound, .list]
    }

    // Getippt oder per Knopf geantwortet
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive antwort: UNNotificationResponse) async {
        let info = antwort.notification.request.content.userInfo
        let pid = info["pid"] as? String ?? "", aid = info["aid"] as? String ?? ""
        var text: String?
        switch antwort.actionIdentifier {
        case "JA": text = (info["optionen"] as? [String])?.first { $0.lowercased().hasPrefix("ja") } ?? "Ja"
        case "NEIN": text = (info["optionen"] as? [String])?.first { $0.lowercased().hasPrefix("nein") } ?? "Nein"
        case "TEXT": text = (antwort as? UNTextInputNotificationResponse)?.userText
        default: break
        }
        if let text, !text.isEmpty, !pid.isEmpty {
            _ = try? await Verbindung.schicke("antwort", ["pid": pid, "text": text, "quelle": "mitteilung"], als: KernOk.self)
            if let f = beiAntwort { DispatchQueue.main.async { f() } }
        } else if !aid.isEmpty {
            await MainActor.run {
                if let beiTipp { beiTipp(aid) } else { wartend = aid }
            }
        }
    }
}

final class AppDelegat: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = Meldungen.shared
        UhrEmpfang.shared.starte()
        Task { @MainActor in Live.shared.starte() }
        return true
    }
    func application(_ a: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken t: Data) { Meldungen.shared.merke(t) }
    func application(_ a: UIApplication, didFailToRegisterForRemoteNotificationsWithError e: Error) {}
}
