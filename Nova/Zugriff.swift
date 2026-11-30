// Zugriff auf iPhone-Funktionen: fragt iOS einmal für alles um Erlaubnis und reicht Termine, Erinnerungen
// und den ungefähren Standort an Nova-Web weiter (die Seite schickt sie an den Nova-Server, nur im Tailnet).
import Foundation
import EventKit
import Contacts
import CoreLocation
import AVFoundation
import Photos
import UserNotifications
import Speech
import UIKit
import WebKit

final class Zugriff: NSObject, WKScriptMessageHandler, CLLocationManagerDelegate {
    weak var web: WKWebView?
    private let speicher = EKEventStore()
    private let ortung = CLLocationManager()
    private var erlaubnisWarten: (() -> Void)?
    private var ortWarten: ((CLLocation?) -> Void)?
    private let iso = ISO8601DateFormatter()

    override init() {
        super.init()
        ortung.delegate = self
        ortung.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Nachrichten von der Seite
    func userContentController(_ controller: WKUserContentController, didReceive nachricht: WKScriptMessage) {
        guard let d = nachricht.body as? [String: Any], let art = d["art"] as? String else { return }
        switch art {
        case "zugriff":
            Task { await self.alleAnfragen(); await self.melde() }
        case "stand":
            Task { await self.melde() }
        case "einstellungen":
            DispatchQueue.main.async {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
        default:
            break
        }
    }

    // MARK: Erlaubnis
    private func alleAnfragen() async {
        _ = try? await speicher.requestFullAccessToEvents()
        _ = try? await speicher.requestFullAccessToReminders()
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        await ortErlaubnis()
        _ = await AVCaptureDevice.requestAccess(for: .video)
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in c.resume() }
        }
    }

    private func ortErlaubnis() async {
        guard ortung.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.erlaubnisWarten = { c.resume() }
                self.ortung.requestWhenInUseAuthorization()
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined, let w = erlaubnisWarten else { return }
        erlaubnisWarten = nil
        w()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations orte: [CLLocation]) {
        let w = ortWarten; ortWarten = nil; w?(orte.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let w = ortWarten; ortWarten = nil; w?(nil)
    }

    private func stand() async -> [String: String] {
        func kal(_ t: EKEntityType) -> String {
            switch EKEventStore.authorizationStatus(for: t) {
            case .fullAccess: return "ja"
            case .notDetermined: return "offen"
            case .writeOnly: return "teilweise"
            default: return "nein"
            }
        }
        func medien(_ t: AVMediaType) -> String {
            switch AVCaptureDevice.authorizationStatus(for: t) {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        }
        let kontakte: String
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: kontakte = "ja"
        case .notDetermined: kontakte = "offen"
        case .denied, .restricted: kontakte = "nein"
        default: kontakte = "teilweise"
        }
        let ort: String
        switch ortung.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: ort = "ja"
        case .notDetermined: ort = "offen"
        default: ort = "nein"
        }
        let fotos: String
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: fotos = "ja"
        case .limited: fotos = "teilweise"
        case .notDetermined: fotos = "offen"
        default: fotos = "nein"
        }
        let mitteilung: String
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: mitteilung = "ja"
        case .notDetermined: mitteilung = "offen"
        default: mitteilung = "nein"
        }
        let sprache: String
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: sprache = "ja"
        case .notDetermined: sprache = "offen"
        default: sprache = "nein"
        }
        return ["kalender": kal(.event), "erinnerungen": kal(.reminder), "kontakte": kontakte, "standort": ort,
                "kamera": medien(.video), "mikrofon": medien(.audio), "fotos": fotos, "mitteilungen": mitteilung, "sprache": sprache]
    }

    // MARK: Daten
    private func termine() -> [[String: Any]] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let jetzt = Date()
        let bis = Calendar.current.date(byAdding: .day, value: 14, to: jetzt) ?? jetzt
        let filter = speicher.predicateForEvents(withStart: Calendar.current.startOfDay(for: jetzt), end: bis, calendars: nil)
        return speicher.events(matching: filter).sorted { $0.startDate < $1.startDate }.prefix(40).map { e -> [String: Any] in
            ["titel": e.title ?? "", "beginn": iso.string(from: e.startDate), "ende": iso.string(from: e.endDate),
             "ganztags": e.isAllDay, "ort": e.location ?? "", "kalender": e.calendar.title]
        }
    }

    private func erinnerungen() async -> [[String: Any]] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return [] }
        let filter = speicher.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let liste: [EKReminder] = await withCheckedContinuation { c in
            speicher.fetchReminders(matching: filter) { r in c.resume(returning: r ?? []) }
        }
        return liste.prefix(40).map { r -> [String: Any] in
            var e: [String: Any] = ["titel": r.title ?? "", "liste": r.calendar.title]
            if let f = r.dueDateComponents?.date { e["faellig"] = iso.string(from: f) }
            return e
        }
    }

    private func standort() async -> [String: Double]? {
        let s = ortung.authorizationStatus
        guard s == .authorizedWhenInUse || s == .authorizedAlways else { return nil }
        let ort: CLLocation? = await withCheckedContinuation { c in
            DispatchQueue.main.async {
                var fertig = false
                self.ortWarten = { o in if !fertig { fertig = true; c.resume(returning: o) } }
                self.ortung.requestLocation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                    if !fertig { fertig = true; self.ortWarten = nil; c.resume(returning: nil) }
                }
            }
        }
        guard let o = ort else { return nil }
        // gerundet auf etwa einen Kilometer: genug für Wetter und Umgebung
        return ["lat": (o.coordinate.latitude * 100).rounded() / 100, "lon": (o.coordinate.longitude * 100).rounded() / 100]
    }

    /// Schickt Stand und Daten an die Seite. Die Seite leitet sie an den Nova-Server weiter.
    func melde() async {
        var d: [String: Any] = ["stand": await stand(), "termine": termine(), "erinnerungen": await erinnerungen(),
                                "geraet": UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"]
        if let o = await standort() { d["ort"] = o }
        guard let roh = try? JSONSerialization.data(withJSONObject: d), let text = String(data: roh, encoding: .utf8) else { return }
        await MainActor.run {
            _ = self.web?.evaluateJavaScript("window.novaGeraet && window.novaGeraet(\(text))", completionHandler: nil)
        }
    }
}
