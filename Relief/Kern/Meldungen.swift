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
        // Antworten geben Aufträge frei: nur mit entsperrtem Gerät. Die Uhr am Handgelenk gilt als entsperrt.
        let ja = UNNotificationAction(identifier: "JA", title: "Ja", options: [.authenticationRequired])
        let nein = UNNotificationAction(identifier: "NEIN", title: "Nein", options: [.authenticationRequired, .destructive])
        let frei = UNTextInputNotificationAction(identifier: "TEXT", title: "Antworten …", options: [.authenticationRequired],
                                                 textInputButtonTitle: "Senden", textInputPlaceholder: "Deine Antwort an Nova")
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
        Task { await meldeJetzt() }
    }

    /// Wie `melde`, aber zum Abwarten: mit Marken, App-Fassung und Kalenderstand
    @MainActor
    func meldeJetzt() async {
        var push: [String: String] = [:]
        for art in ["apns", "livestart"] {
            if let m = UserDefaults.standard.string(forKey: "nova.push." + art) { push[art] = m }
        }
        guard !push.isEmpty else { return }
        let geraet = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let fassung = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        var daten = await Kalender.shared.fuerNova()
        daten["geraet"] = geraet
        daten["app"] = fassung
        daten["push"] = push
        _ = try? await Verbindung.schicke("geraet", daten, als: KernOk.self)
    }

    // Meldung kommt, während die App offen ist: trotzdem zeigen
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        if let f = beiAntwort { DispatchQueue.main.async { f() } }
        return [.banner, .sound, .list]
    }

    // Getippt oder per Knopf geantwortet
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive antwort: UNNotificationResponse) async {
        let inhalt = antwort.notification.request.content
        let info = inhalt.userInfo
        // Ohne Projekt und Auftrag geht nichts weiter – es gibt keine Vorgabewerte
        guard let pid = info["pid"] as? String, !pid.isEmpty, let aid = info["aid"] as? String, !aid.isEmpty else { return }
        var text: String?
        switch antwort.actionIdentifier {
        case "JA": text = (info["optionen"] as? [String])?.first { $0.lowercased().hasPrefix("ja") } ?? "Ja"
        case "NEIN": text = (info["optionen"] as? [String])?.first { $0.lowercased().hasPrefix("nein") } ?? "Nein"
        case "TEXT": text = (antwort as? UNTextInputNotificationResponse)?.userText
        default: break
        }
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Die Antwort gilt genau für die Frage aus dieser Meldung; ist sie nicht mehr offen, lehnt der Kern ab
            let daten: [String: Any] = ["pid": pid, "aid": aid, "frage_id": FragenID.bilde(aid: aid, text: inhalt.body), "text": text, "quelle": "mitteilung"]
            if (try? await Verbindung.schicke("antwort", daten, als: KernOk.self)) != nil { entferne(aid: aid) }
            if let f = beiAntwort { DispatchQueue.main.async { f() } }
        } else if antwort.actionIdentifier == UNNotificationDefaultActionIdentifier {
            await MainActor.run {
                if let beiTipp { beiTipp(aid) } else { wartend = aid }
            }
        }
    }

    /// Beantwortete Meldungen verschwinden – auf dem Sperrbildschirm und auf der Uhr.
    func entferne(aid: String) {
        let z = UNUserNotificationCenter.current()
        z.getDeliveredNotifications { liste in
            let weg = liste.filter { $0.request.content.userInfo["aid"] as? String == aid }.map { $0.request.identifier }
            if !weg.isEmpty { z.removeDeliveredNotifications(withIdentifiers: weg) }
        }
    }

    /// Meldungen mit Antwort-Knöpfen bleiben nur stehen, solange ihre Frage offen ist.
    /// `vor`: Beginn des Abrufs, aus dem `offen` stammt – später zugestellte Meldungen bleiben unangetastet.
    func raeumeAuf(offen: Set<String>, vor: Date) {
        let z = UNUserNotificationCenter.current()
        z.getDeliveredNotifications { liste in
            let weg = liste.filter { n in
                guard n.request.content.categoryIdentifier.hasPrefix("FRAGE"), let aid = n.request.content.userInfo["aid"] as? String else { return false }
                return n.date < vor && !offen.contains(aid)
            }.map { $0.request.identifier }
            if !weg.isEmpty { z.removeDeliveredNotifications(withIdentifiers: weg) }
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
