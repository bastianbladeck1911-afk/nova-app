// Zugriff auf iPhone-Funktionen: fragt iOS um Erlaubnis, prüft jede Berechtigung mit einem echten Test
// und reicht Termine, Erinnerungen und den ungefähren Standort an Nova-Web weiter (die Seite schickt sie an den Nova-Server).
import Foundation
import EventKit
import Contacts
import CoreLocation
import AVFoundation
import Photos
import UserNotifications
import Speech
import CoreMotion
import CoreBluetooth
import Network
import HealthKit
import HomeKit
import LocalAuthentication
import MediaPlayer
import AppTrackingTransparency
import Intents
import CoreNFC
import NetworkExtension
import NearbyInteraction
import UIKit
import WebKit

final class Zugriff: NSObject, WKScriptMessageHandler, CLLocationManagerDelegate, CBCentralManagerDelegate,
                     HMHomeManagerDelegate, UNUserNotificationCenterDelegate, NFCNDEFReaderSessionDelegate {
    weak var web: WKWebView?
    /// Nur diese Adresse (Nova-Server) darf die Brücke nutzen und Daten bekommen.
    var adresse: URL?
    let speicher = EKEventStore()
    private let ortung = CLLocationManager()
    private let schritte = CMPedometer()
    private let gesundheit = HKHealthStore()
    private var zentrale: CBCentralManager?
    private var haus: HMHomeManager?
    private var nfc: NFCNDEFReaderSession?
    private var erlaubnisWarten: (() -> Void)?
    private var ortWarten: ((CLLocation?) -> Void)?
    private var blauWarten: (() -> Void)?
    private var hausWarten: (() -> Void)?
    private var nfcWarten: ((String) -> Void)?
    private var netzStand = "offen"
    private let iso = ISO8601DateFormatter()
    private let gesundheitsTypen: Set<HKObjectType> = Set([HKQuantityTypeIdentifier.stepCount, .heartRate, .activeEnergyBurned]
        .compactMap { HKObjectType.quantityType(forIdentifier: $0) } as [HKObjectType]
        + [HKObjectType.categoryType(forIdentifier: .sleepAnalysis)].compactMap { $0 } as [HKObjectType])

    /// Eine gemeinsame Instanz für die ganze App (native Ansichten und die alte Web-Brücke).
    static let shared = Zugriff()
    /// Ziel für Diktat-Ergebnisse in der nativen App (sonst geht es an die Web-Seite).
    var diktatZiel: (([String: Any]) -> Void)?

    static let alle = ["kalender", "erinnerungen", "kontakte", "fotos", "kamera", "mikrofon", "sprache", "standort", "standortImmer",
                       "mitteilungen", "bewegung", "bluetooth", "lokalesNetz", "gesundheit", "home", "faceid", "musik", "tracking", "siri", "nfc",
                       "genauerOrt", "zeitkritisch", "kritisch", "fokus", "wlan", "hintergrund", "zwischenablage", "naehe",
                       "bildschirmzeit", "geraetinfo", "haptik"]

    override init() {
        super.init()
        ortung.delegate = self
        ortung.desiredAccuracy = kCLLocationAccuracyKilometer
        // Mitteilungen behandelt der Rufer (Antwort-Knöpfe, Anruf)
    }

    // MARK: Brücke
    func userContentController(_ controller: WKUserContentController, didReceive nachricht: WKScriptMessage) {
        let o = nachricht.frameInfo.securityOrigin
        guard nachricht.frameInfo.isMainFrame, let a = adresse, o.protocol == a.scheme, o.host == a.host,
              o.port == (a.port ?? 0) || (o.port == 0 && a.port == nil) || (o.port == 443 && a.port == nil),
              let d = nachricht.body as? [String: Any], let art = d["art"] as? String else { return }
        let was = d["was"] as? String ?? "alle"
        switch art {
        case "stand":
            Task { await self.antworte(["art": "stand", "stand": await self.standAlle()]) }
        case "anfragen", "zugriff":
            Task {
                for k in (was == "alle" ? Zugriff.alle : [was]) where Zugriff.alle.contains(k) { await self.frage(k) }
                await self.antworte(["art": "stand", "stand": await self.standAlle()])
                await self.melde()
            }
        case "teste":
            Task {
                guard Zugriff.alle.contains(was) else { return }
                let (ok, text) = await self.teste(was)
                await self.antworte(["art": "test", "was": was, "ok": ok, "text": text, "stand": await self.standAlle()])
            }
        case "erinnerung":
            Task {
                let (ok, text) = self.erinnerungAendern(d)
                await self.antworte(["art": "bearbeitet", "ok": ok, "text": text])
                await self.melde()
            }
        case "termin":
            Task {
                let (ok, text) = self.terminAendern(d)
                await self.antworte(["art": "bearbeitet", "ok": ok, "text": text])
                await self.melde()
            }
        case "diktat":                                  // Frag Nova per Sprache
            if (d["aktion"] as? String) == "start" { Task { await self.diktatStart() } }
            else { DispatchQueue.main.async { self.diktatStopp() } }
        case "melde":                                   // Seite wurde neu geladen: Termine, Erinnerungen, Ort frisch schicken
            Task { await self.melde() }
        case "einstellungen":
            DispatchQueue.main.async {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
        default:
            break
        }
    }

    /// Zeigt die Ansicht gerade wirklich Nova? Sonst gehen keine Daten an die Seite.
    @MainActor private func istNova() -> Bool {
        guard let u = web?.url, let a = adresse else { return false }
        return u.scheme == a.scheme && u.host == a.host && u.port == a.port
    }

    private func antworte(_ d: [String: Any]) async {
        guard let roh = try? JSONSerialization.data(withJSONObject: d), let text = String(data: roh, encoding: .utf8) else { return }
        await MainActor.run {
            guard self.istNova() else { return }
            _ = self.web?.evaluateJavaScript("window.novaZugriff && window.novaZugriff(\(text))", completionHandler: nil)
        }
    }

    /// Hat die App diese Fähigkeit wirklich? Gelesen aus der Code-Signatur der App selbst (bei TestFlight und App Store
    /// entfernt Apple das eingebettete Profil, die Signatur bleibt). Ohne Fähigkeit stürzen manche Apple-Schnittstellen ab.
    private static let berechtigungen: String = {
        var teile: [String] = []
        if let pfad = Bundle.main.executablePath, let roh = try? Data(contentsOf: URL(fileURLWithPath: pfad), options: .alwaysMapped) {
            let anfang = Data([0x3C, 0x70, 0x6C, 0x69, 0x73, 0x74]), ende = Data([0x3C, 0x2F, 0x70, 0x6C, 0x69, 0x73, 0x74, 0x3E])   // „<plist“ und „</plist>“ als Bytes, damit die Suche nicht ihre eigenen Texte findet
            var ab = roh.startIndex
            while let a = roh.range(of: anfang, in: ab..<roh.endIndex), let b = roh.range(of: ende, in: a.upperBound..<roh.endIndex) {
                if b.upperBound - a.lowerBound < 200_000, let t = String(data: roh[a.lowerBound..<b.upperBound], encoding: .utf8) { teile.append(t) }
                ab = b.upperBound
            }
        }
        if let pfad = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
           let roh = try? Data(contentsOf: URL(fileURLWithPath: pfad)), let t = String(data: roh, encoding: .isoLatin1) { teile.append(t) }
        return teile.joined(separator: "\n")
    }()

    private func faehig(_ schluessel: String) -> Bool {
        Zugriff.berechtigungen.contains("<key>" + schluessel + "</key>")
    }

    // MARK: Stand
    func standAlle() async -> [String: String] {
        var s: [String: String] = [:]
        for k in Zugriff.alle { s[k] = await stand(k) }
        return s
    }

    func stand(_ k: String) async -> String {
        switch k {
        case "kalender", "erinnerungen":
            switch EKEventStore.authorizationStatus(for: k == "kalender" ? .event : .reminder) {
            case .fullAccess: return "ja"
            case .writeOnly: return "teilweise"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "kontakte":
            switch CNContactStore.authorizationStatus(for: .contacts) {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            case .denied, .restricted: return "nein"
            default: return "teilweise"
            }
        case "fotos":
            switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
            case .authorized: return "ja"
            case .limited: return "teilweise"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "kamera", "mikrofon":
            switch AVCaptureDevice.authorizationStatus(for: k == "kamera" ? .video : .audio) {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "sprache":
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "standort":
            switch ortung.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "standortImmer":
            switch ortung.authorizationStatus {
            case .authorizedAlways: return "ja"
            case .authorizedWhenInUse: return "teilweise"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "mitteilungen":
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "bewegung":
            switch CMMotionActivityManager.authorizationStatus() {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "bluetooth":
            switch CBManager.authorization {
            case .allowedAlways: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "lokalesNetz":
            return netzStand
        case "gesundheit":
            guard HKHealthStore.isHealthDataAvailable() else { return "nicht da" }
            guard faehig("com.apple.developer.healthkit") else { return "fehlt" }
            let s = try? await gesundheit.statusForAuthorizationRequest(toShare: [], read: gesundheitsTypen)
            guard s == .unnecessary else { return "offen" }
            return UserDefaults.standard.bool(forKey: "nova.healthGelesen") ? "ja" : "gefragt"   // iOS verrät Leserechte nicht: ein gelungener Test zählt
        case "home":
            guard faehig("com.apple.developer.homekit") else { return "fehlt" }
            if haus == nil && UserDefaults.standard.bool(forKey: "nova.homeGefragt") { await hausStart() }   // schon einmal gefragt: still neu verbinden
            guard let h = haus else { return "offen" }
            return h.authorizationStatus.contains(.authorized) ? "ja" : h.authorizationStatus.contains(.determined) ? "nein" : "offen"
        case "faceid":
            let c = LAContext(); var f: NSError?
            if c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &f) { return "ja" }
            return (f?.code == LAError.biometryNotAvailable.rawValue) ? "nein" : "offen"
        case "musik":
            switch MPMediaLibrary.authorizationStatus() {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "tracking":
            switch ATTrackingManager.trackingAuthorizationStatus {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "siri":
            guard faehig("com.apple.developer.siri") else { return "fehlt" }
            switch INPreferences.siriAuthorizationStatus() {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "nfc":
            guard faehig("com.apple.developer.nfc.readersession.formats") else { return "fehlt" }
            return NFCNDEFReaderSession.readingAvailable ? "ja" : "nicht da"
        case "genauerOrt":
            if ortung.authorizationStatus == .notDetermined { return "offen" }
            return ortung.accuracyAuthorization == .fullAccuracy ? "ja" : "teilweise"
        case "zeitkritisch", "kritisch":
            let schluessel = k == "zeitkritisch" ? "com.apple.developer.usernotifications.time-sensitive" : "com.apple.developer.usernotifications.critical-alerts"
            guard faehig(schluessel) else { return "fehlt" }
            let e = await UNUserNotificationCenter.current().notificationSettings()
            let w = k == "zeitkritisch" ? e.timeSensitiveSetting : e.criticalAlertSetting
            return w == .enabled ? "ja" : (e.authorizationStatus == .notDetermined ? "offen" : "nein")
        case "fokus":
            guard faehig("com.apple.developer.usernotifications.communication") else { return "fehlt" }
            switch INFocusStatusCenter.default.authorizationStatus {
            case .authorized: return "ja"
            case .notDetermined: return "offen"
            default: return "nein"
            }
        case "wlan":
            guard faehig("com.apple.developer.networking.wifi-info") else { return "fehlt" }
            let s = ortung.authorizationStatus
            return (s == .authorizedWhenInUse || s == .authorizedAlways) ? "ja" : "offen"
        case "hintergrund":
            let s = await MainActor.run { UIApplication.shared.backgroundRefreshStatus }
            return s == .available ? "ja" : "nein"
        case "zwischenablage":
            return "jedesmal"
        case "naehe":
            return NISession.deviceCapabilities.supportsPreciseDistanceMeasurement ? "ja" : "nicht da"
        case "bildschirmzeit":
            return "fehlt"
        case "geraetinfo", "haptik":
            return "ja"
        default:
            return "offen"
        }
    }

    // MARK: Erlaubnis anfragen
    func frage(_ k: String) async {
        switch k {
        case "kalender": _ = try? await speicher.requestFullAccessToEvents()
        case "erinnerungen": _ = try? await speicher.requestFullAccessToReminders()
        case "kontakte": _ = try? await CNContactStore().requestAccess(for: .contacts)
        case "fotos": _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        case "kamera": _ = await AVCaptureDevice.requestAccess(for: .video)
        case "mikrofon": _ = await AVCaptureDevice.requestAccess(for: .audio)
        case "sprache":
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in SFSpeechRecognizer.requestAuthorization { _ in c.resume() } }
        case "standort": await ortErlaubnis(immer: false)
        case "standortImmer": await ortErlaubnis(immer: true)
        case "mitteilungen": _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        case "bewegung": _ = await schritteHeute()
        case "bluetooth": await blauStart()
        case "lokalesNetz": _ = await netzSuche()
        case "gesundheit":
            if HKHealthStore.isHealthDataAvailable() && faehig("com.apple.developer.healthkit") {
                try? await gesundheit.requestAuthorization(toShare: [], read: gesundheitsTypen)
                _ = await teste("gesundheit")                  // gleich einmal lesen: so weiß die App, ob es erlaubt ist
            }
        case "home": await hausStart()
        case "faceid": _ = await faceID()
        case "musik":
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in MPMediaLibrary.requestAuthorization { _ in c.resume() } }
        case "tracking":
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async { ATTrackingManager.requestTrackingAuthorization { _ in c.resume() } }
            }
        case "siri":
            if faehig("com.apple.developer.siri") {
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in INPreferences.requestSiriAuthorization { _ in c.resume() } }
            }
        case "genauerOrt":
            if ortung.authorizationStatus == .notDetermined { await ortErlaubnis(immer: false) }
            if ortung.accuracyAuthorization != .fullAccuracy { _ = try? await ortung.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Nova") }
        case "zeitkritisch":
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        case "kritisch":
            if faehig("com.apple.developer.usernotifications.critical-alerts") {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .criticalAlert])
            }
        case "fokus":
            if faehig("com.apple.developer.usernotifications.communication"),
               Bundle.main.object(forInfoDictionaryKey: "NSFocusStatusUsageDescription") != nil {   // ohne Erklärungstext beendet iOS die App
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in INFocusStatusCenter.default.requestAuthorization { _ in c.resume() } }
            }
        case "wlan":
            await ortErlaubnis(immer: false)
        default: break      // NFC braucht keine Erlaubnis, nur einen Scan
        }
    }

    private func ortErlaubnis(immer: Bool) async {
        let s = ortung.authorizationStatus
        if !immer && s != .notDetermined { return }
        if immer && !(s == .notDetermined || s == .authorizedWhenInUse) { return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                var fertig = false
                self.erlaubnisWarten = { if !fertig { fertig = true; c.resume() } }
                if immer { self.ortung.requestAlwaysAuthorization() } else { self.ortung.requestWhenInUseAuthorization() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if !fertig { fertig = true; self.erlaubnisWarten = nil; c.resume() } }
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

    private func blauStart() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                var fertig = false
                self.blauWarten = { if !fertig { fertig = true; c.resume() } }
                if self.zentrale == nil { self.zentrale = CBCentralManager(delegate: self, queue: nil) } else { self.blauWarten?() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if !fertig { fertig = true; self.blauWarten = nil; c.resume() } }
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let w = blauWarten; blauWarten = nil; w?()
    }

    private func hausStart() async {
        guard faehig("com.apple.developer.homekit") else { return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                var fertig = false
                self.hausWarten = { if !fertig { fertig = true; c.resume() } }
                if self.haus == nil { let h = HMHomeManager(); h.delegate = self; self.haus = h; UserDefaults.standard.set(true, forKey: "nova.homeGefragt") } else { self.hausWarten?() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if !fertig { fertig = true; self.hausWarten = nil; c.resume() } }
            }
        }
    }

    func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        let w = hausWarten; hausWarten = nil; w?()
    }

    func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        if status.contains(.determined) { let w = hausWarten; hausWarten = nil; w?() }
    }

    private func faceID() async -> (Bool, String) {
        let c = LAContext(); var f: NSError?
        guard c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &f) else {
            return (false, "Face ID ist nicht verfügbar oder nicht erlaubt.")
        }
        do {
            let ok = try await c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Nova prüft Face ID.")
            return (ok, ok ? "Face ID hat dich erkannt." : "Face ID hat abgelehnt.")
        } catch {
            return (false, "Face ID abgebrochen.")
        }
    }

    private func schritteHeute() async -> Int? {
        guard CMPedometer.isStepCountingAvailable() else { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<Int?, Never>) in
            schritte.queryPedometerData(from: Calendar.current.startOfDay(for: Date()), to: Date()) { d, _ in
                c.resume(returning: d?.numberOfSteps.intValue)
            }
        }
    }

    private func netzSuche() async -> Int {
        await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in
            let suche = NWBrowser(for: .bonjour(type: "_airplay._tcp", domain: nil), using: .tcp)
            var anzahl = 0, abgelehnt = false, fertig = false
            suche.stateUpdateHandler = { s in
                if case .waiting = s { abgelehnt = true }
                if case .failed = s { abgelehnt = true }
            }
            suche.browseResultsChangedHandler = { r, _ in anzahl = r.count }
            suche.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard !fertig else { return }
                fertig = true
                suche.cancel()
                self.netzStand = anzahl > 0 ? "ja" : (abgelehnt ? "nein" : "gefragt")
                c.resume(returning: anzahl)
            }
        }
    }

    // MARK: Tests
    func teste(_ k: String) async -> (Bool, String) {
        if await stand(k) == "offen" { await frage(k) }
        switch k {
        case "kalender":
            let n = termine().count
            return (EKEventStore.authorizationStatus(for: .event) == .fullAccess, "\(n) Termine in den nächsten 14 Tagen gelesen.")
        case "erinnerungen":
            let n = await erinnerungen().count
            return (EKEventStore.authorizationStatus(for: .reminder) == .fullAccess, "\(n) offene Erinnerungen gelesen.")
        case "kontakte":
            let s = CNContactStore()
            let n = (try? s.unifiedContacts(matching: CNContact.predicateForContactsInContainer(withIdentifier: s.defaultContainerIdentifier()),
                                            keysToFetch: [CNContactGivenNameKey as CNKeyDescriptor]).count) ?? 0
            return (n > 0, "\(n) Kontakte lesbar.")
        case "fotos":
            let n = PHAsset.fetchAssets(with: nil).count
            return (n > 0, "\(n) Fotos und Videos sichtbar.")
        case "kamera":
            let ok = AVCaptureDevice.authorizationStatus(for: .video) == .authorized && AVCaptureDevice.default(for: .video) != nil
            return (ok, ok ? "Kamera ist bereit." : "Kamera nicht erlaubt.")
        case "mikrofon":
            let ok = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
            return (ok, ok ? "Mikrofon ist bereit." : "Mikrofon nicht erlaubt.")
        case "sprache":
            let r = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
            let ok = SFSpeechRecognizer.authorizationStatus() == .authorized && (r?.isAvailable ?? false)
            return (ok, ok ? "Deutsche Spracherkennung ist bereit\(r?.supportsOnDeviceRecognition == true ? ", auch ohne Internet" : "")." : "Spracherkennung nicht verfügbar.")
        case "standort", "standortImmer":
            if let o = await standort() { return (true, "Standort ermittelt (auf etwa 1 km gerundet)" + ((o["name"] as? String).map { ": \($0)." } ?? ".")) }
            return (false, "Kein Standort bekommen.")
        case "mitteilungen":
            let inhalt = UNMutableNotificationContent()
            inhalt.title = "Nova"; inhalt.body = "Mitteilungen funktionieren."
            let r = UNNotificationRequest(identifier: "nova-test", content: inhalt, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false))
            do { try await UNUserNotificationCenter.current().add(r); return (true, "Testmitteilung kommt in 2 Sekunden.") }
            catch { return (false, "Mitteilung nicht erlaubt.") }
        case "bewegung":
            if let n = await schritteHeute() { return (true, "Heute \(n) Schritte gezählt.") }
            return (false, "Bewegungsdaten nicht verfügbar.")
        case "bluetooth":
            await blauStart()
            let z: String
            switch zentrale?.state {
            case .poweredOn: z = "Bluetooth ist an und nutzbar."
            case .poweredOff: z = "Erlaubt, aber Bluetooth ist ausgeschaltet."
            case .unauthorized: z = "Bluetooth nicht erlaubt."
            default: z = "Bluetooth-Zustand unklar."
            }
            return (zentrale?.state == .poweredOn, z)
        case "lokalesNetz":
            let n = await netzSuche()
            return (n > 0, n > 0 ? "\(n) AirPlay-Geräte im Heimnetz gefunden." : "Nichts gefunden (nicht erlaubt oder nicht im WLAN).")
        case "gesundheit":
            guard faehig("com.apple.developer.healthkit") else { return (false, "Der App fehlt die Health-Fähigkeit (Signatur).") }
            guard let typ = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return (false, "Health nicht verfügbar.") }
            let filter = HKQuery.predicateForSamples(withStart: Calendar.current.startOfDay(for: Date()), end: Date())
            let n: Double? = await withCheckedContinuation { c in
                gesundheit.execute(HKStatisticsQuery(quantityType: typ, quantitySamplePredicate: filter, options: .cumulativeSum) { _, s, _ in
                    c.resume(returning: s?.sumQuantity()?.doubleValue(for: .count()))
                })
            }
            UserDefaults.standard.set(n != nil, forKey: "nova.healthGelesen")
            if let n { return (true, "Health: heute \(Int(n)) Schritte.") }
            return (false, "Health liefert nichts (nicht erlaubt oder keine Daten).")
        case "home":
            guard faehig("com.apple.developer.homekit") else { return (false, "Der App fehlt die Home-Fähigkeit (Signatur).") }
            await hausStart()
            let homes = haus?.homes ?? []
            let geraete = homes.reduce(0) { $0 + $1.accessories.count }
            return (!homes.isEmpty, "\(homes.count) Zuhause mit \(geraete) Geräten sichtbar (nur gelesen, nichts geschaltet).")
        case "faceid":
            return await faceID()
        case "musik":
            let n = MPMediaQuery.songs().items?.count ?? 0
            return (MPMediaLibrary.authorizationStatus() == .authorized, "\(n) Titel in deiner Musikmediathek.")
        case "tracking":
            let ok = ATTrackingManager.trackingAuthorizationStatus == .authorized
            return (ok, ok ? "Tracking erlaubt (Nova nutzt es nicht)." : "Tracking abgelehnt, das ist in Ordnung.")
        case "siri":
            guard faehig("com.apple.developer.siri") else { return (false, "Der App fehlt die Siri-Fähigkeit (Signatur).") }
            let ok = INPreferences.siriAuthorizationStatus() == .authorized
            return (ok, ok ? "Siri darf Nova nutzen." : "Siri nicht erlaubt.")
        case "nfc":
            guard faehig("com.apple.developer.nfc.readersession.formats") else { return (false, "Der App fehlt die NFC-Fähigkeit (Signatur).") }
            guard NFCNDEFReaderSession.readingAvailable else { return (false, "NFC ist auf diesem Gerät nicht verfügbar.") }
            let text: String = await withCheckedContinuation { c in
                DispatchQueue.main.async {
                    var fertig = false
                    self.nfcWarten = { t in if !fertig { fertig = true; c.resume(returning: t) } }
                    let s = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: true)
                    s.alertMessage = "Halte das iPhone an einen NFC-Tag."
                    self.nfc = s
                    s.begin()
                }
            }
            return (text.hasPrefix("Tag"), text)
        case "genauerOrt":
            let genau = ortung.accuracyAuthorization == .fullAccuracy
            return (genau, genau ? "Genauer Standort ist erlaubt." : "Nur ungefährer Standort erlaubt.")
        case "zeitkritisch":
            let inhalt = UNMutableNotificationContent()
            inhalt.title = "Nova"; inhalt.body = "Zeitkritische Mitteilung funktioniert."; inhalt.interruptionLevel = .timeSensitive
            let r = UNNotificationRequest(identifier: "nova-zeit", content: inhalt, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false))
            do { try await UNUserNotificationCenter.current().add(r) } catch { return (false, "Nicht erlaubt.") }
            let w = await UNUserNotificationCenter.current().notificationSettings().timeSensitiveSetting
            return (w == .enabled, w == .enabled ? "Testmitteilung kommt, auch im Fokus." : "Mitteilung kommt, Zeitkritisch ist aber aus.")
        case "kritisch":
            return (false, "Kritische Hinweise brauchen eine Sondergenehmigung von Apple.")
        case "fokus":
            guard faehig("com.apple.developer.usernotifications.communication") else { return (false, "Der App fehlt die Fokus-Fähigkeit (Signatur).") }
            guard INFocusStatusCenter.default.authorizationStatus == .authorized else { return (false, "Fokus-Status nicht erlaubt.") }
            let an = INFocusStatusCenter.default.focusStatus.isFocused ?? false
            return (true, an ? "Du bist gerade in einem Fokus." : "Gerade ist kein Fokus an.")
        case "wlan":
            guard faehig("com.apple.developer.networking.wifi-info") else { return (false, "Der App fehlt die WLAN-Fähigkeit (Signatur).") }
            if let n = await NEHotspotNetwork.fetchCurrent() { return (true, "Verbunden mit WLAN „\(n.ssid)“.") }
            return (false, "Kein WLAN erkannt (oder Standort nicht erlaubt).")
        case "hintergrund":
            let ok = await stand(k) == "ja"
            return (ok, ok ? "Hintergrundaktualisierung ist an." : "Hintergrundaktualisierung ist aus.")
        case "zwischenablage":
            let text: String? = await MainActor.run { UIPasteboard.general.string }
            return (text != nil, text != nil ? "Zwischenablage gelesen (\(text!.count) Zeichen)." : "Zwischenablage leer oder nicht erlaubt.")
        case "naehe":
            let ok = NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
            return (ok, ok ? "Ultrabreitband vorhanden: genaue Entfernung zu anderen Geräten möglich." : "Kein Ultrabreitband auf diesem Gerät.")
        case "bildschirmzeit":
            return (false, "Bildschirmzeit braucht eine Sondergenehmigung von Apple.")
        case "geraetinfo":
            let (modell, version, akku): (String, String, Float) = await MainActor.run {
                UIDevice.current.isBatteryMonitoringEnabled = true
                return (UIDevice.current.model, UIDevice.current.systemVersion, UIDevice.current.batteryLevel)
            }
            let frei = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage) ?? nil
            let gb = frei.map { String(format: "%.0f GB frei", Double($0) / 1_000_000_000) } ?? "Speicher unbekannt"
            return (true, "\(modell), iOS \(version), Akku \(akku >= 0 ? "\(Int(akku * 100)) %" : "unbekannt"), \(gb).")
        case "haptik":
            await MainActor.run { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
            return (true, "Hast du es gespürt?")
        default:
            return (false, "Unbekannt.")
        }
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        let w = nfcWarten; nfcWarten = nil; w?("Tag gelesen (\(messages.count) Nachricht\(messages.count == 1 ? "" : "en")).")
    }

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let w = nfcWarten; nfcWarten = nil; w?("NFC funktioniert, aber kein Tag gelesen.")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler fertig: @escaping (UNNotificationPresentationOptions) -> Void) {
        fertig([.banner, .sound])
    }

    // MARK: Bearbeiten (Erinnerungen und Kalender)
    private func datum(_ s: String) -> Date? {
        if let d = iso.date(from: s) { return d }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    func erinnerungAendern(_ d: [String: Any]) -> (Bool, String) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return (false, "Erinnerungen sind nicht erlaubt.") }
        let aktion = d["aktion"] as? String ?? ""
        let r: EKReminder
        if aktion == "neu" {
            r = EKReminder(eventStore: speicher)
            guard let liste = speicher.defaultCalendarForNewReminders() else { return (false, "Keine Erinnerungsliste gefunden.") }
            r.calendar = liste
        } else {
            guard let id = d["id"] as? String, let x = speicher.calendarItem(withIdentifier: id) as? EKReminder else {
                return (false, "Erinnerung nicht gefunden.")
            }
            r = x
        }
        if aktion == "loeschen" {
            do { try speicher.remove(r, commit: true); return (true, "Erinnerung gelöscht.") } catch { return (false, "Löschen ging nicht.") }
        }
        if let t = d["titel"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { r.title = String(t.prefix(300)) }
        if aktion == "erledigt" { r.isCompleted = (d["wert"] as? Bool) ?? true }
        if let f = d["faellig"] as? String {
            if f.isEmpty { r.dueDateComponents = nil }
            else if let dt = datum(f) { r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dt) }
        }
        if aktion == "neu" && (r.title ?? "").isEmpty { return (false, "Titel fehlt.") }
        do { try speicher.save(r, commit: true); return (true, aktion == "erledigt" ? "Erledigt." : "Erinnerung gesichert.") }
        catch { return (false, "Sichern ging nicht.") }
    }

    func terminAendern(_ d: [String: Any]) -> (Bool, String) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return (false, "Kalender ist nicht erlaubt.") }
        let aktion = d["aktion"] as? String ?? ""
        let e: EKEvent
        if aktion == "neu" {
            e = EKEvent(eventStore: speicher)
            guard let k = speicher.defaultCalendarForNewEvents else { return (false, "Kein Kalender gefunden.") }
            e.calendar = k
        } else {
            guard let id = d["id"] as? String, let x = speicher.event(withIdentifier: id) else { return (false, "Termin nicht gefunden.") }
            e = x
        }
        if aktion == "loeschen" {
            do { try speicher.remove(e, span: .thisEvent, commit: true); return (true, "Termin gelöscht.") } catch { return (false, "Löschen ging nicht.") }
        }
        if let t = d["titel"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { e.title = String(t.prefix(300)) }
        if let o = d["ort"] as? String { e.location = o.isEmpty ? nil : String(o.prefix(200)) }
        if let g = d["ganztags"] as? Bool { e.isAllDay = g }
        if let b = d["beginn"] as? String, let dt = datum(b) { e.startDate = dt }
        if let b = d["ende"] as? String, let dt = datum(b) { e.endDate = dt }
        guard e.startDate != nil else { return (false, "Beginn fehlt.") }
        if e.endDate == nil || e.endDate < e.startDate { e.endDate = e.startDate.addingTimeInterval(3600) }
        if aktion == "neu" && (e.title ?? "").isEmpty { return (false, "Titel fehlt.") }
        do { try speicher.save(e, span: .thisEvent, commit: true); return (true, "Termin gesichert.") }
        catch { return (false, "Sichern ging nicht.") }
    }

    // MARK: Daten für Nova
    func termine() -> [[String: Any]] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let jetzt = Date()
        let bis = Calendar.current.date(byAdding: .day, value: 14, to: jetzt) ?? jetzt
        let filter = speicher.predicateForEvents(withStart: Calendar.current.startOfDay(for: jetzt), end: bis, calendars: nil)
        return speicher.events(matching: filter).sorted { $0.startDate < $1.startDate }.prefix(40).map { e -> [String: Any] in
            ["id": e.eventIdentifier ?? "", "titel": e.title ?? "", "beginn": iso.string(from: e.startDate), "ende": iso.string(from: e.endDate),
             "ganztags": e.isAllDay, "ort": e.location ?? "", "kalender": e.calendar.title]
        }
    }

    func erinnerungen() async -> [[String: Any]] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return [] }
        let filter = speicher.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let liste: [EKReminder] = await withCheckedContinuation { c in
            speicher.fetchReminders(matching: filter) { r in c.resume(returning: r ?? []) }
        }
        return liste.prefix(40).map { r -> [String: Any] in
            var e: [String: Any] = ["id": r.calendarItemIdentifier, "titel": r.title ?? "", "liste": r.calendar.title]
            if let f = r.dueDateComponents?.date { e["faellig"] = iso.string(from: f) }
            return e
        }
    }

    private let ortsnamen = CLGeocoder()
    func standort() async -> [String: Any]? {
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
        var d: [String: Any] = ["lat": (o.coordinate.latitude * 100).rounded() / 100, "lon": (o.coordinate.longitude * 100).rounded() / 100]
        // Ortsname direkt auf dem iPhone ermitteln (Apple, kein fremder Dienst), z. B. für „Bedeckt in Schwäbisch Gmünd“
        if let p = try? await ortsnamen.reverseGeocodeLocation(o, preferredLocale: Locale(identifier: "de_DE")).first,
           let name = p.locality ?? p.subAdministrativeArea { d["name"] = name }
        return d
    }

    // MARK: Diktat (Spracherkennung auf dem iPhone, wenn möglich ohne Internet)
    private var diktatMotor: AVAudioEngine?
    private var diktatAnfrage: SFSpeechAudioBufferRecognitionRequest?
    private var diktatAufgabe: SFSpeechRecognitionTask?

    private func diktatMelde(_ d: [String: Any]) {
        if let ziel = diktatZiel { DispatchQueue.main.async { ziel(d) }; return }
        guard let roh = try? JSONSerialization.data(withJSONObject: d), let text = String(data: roh, encoding: .utf8) else { return }
        Task { @MainActor in
            guard self.istNova() else { return }
            _ = self.web?.evaluateJavaScript("window.novaDiktat && window.novaDiktat(\(text))", completionHandler: nil)
        }
    }

    func diktatStart() async {
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined { await frage("sprache") }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { await frage("mikrofon") }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            diktatMelde(["fehler": "Bitte Mikrofon und Spracherkennung erlauben (Einstellungen › Zugriff)."]); return
        }
        await MainActor.run {
            self.diktatStopp()
            guard let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), erkenner.isAvailable else {
                self.diktatMelde(["fehler": "Spracherkennung ist gerade nicht verfügbar."]); return
            }
            do {
                let sitzung = AVAudioSession.sharedInstance()
                try sitzung.setCategory(.record, mode: .measurement, options: .duckOthers)
                try sitzung.setActive(true, options: .notifyOthersOnDeactivation)
                let anfrage = SFSpeechAudioBufferRecognitionRequest()
                anfrage.shouldReportPartialResults = true
                if erkenner.supportsOnDeviceRecognition { anfrage.requiresOnDeviceRecognition = true }
                let motor = AVAudioEngine()
                let eingang = motor.inputNode
                eingang.installTap(onBus: 0, bufferSize: 1024, format: eingang.outputFormat(forBus: 0)) { puffer, _ in anfrage.append(puffer) }
                motor.prepare()
                try motor.start()
                self.diktatMotor = motor; self.diktatAnfrage = anfrage
                self.diktatAufgabe = erkenner.recognitionTask(with: anfrage) { [weak self] ergebnis, fehler in
                    guard let self else { return }
                    if let e = ergebnis {
                        self.diktatMelde(["text": e.bestTranscription.formattedString, "fertig": e.isFinal])
                        if e.isFinal { DispatchQueue.main.async { self.diktatStopp() } }
                    } else if fehler != nil, self.diktatMotor != nil {
                        self.diktatMelde(["fertig": true]); DispatchQueue.main.async { self.diktatStopp() }
                    }
                }
            } catch {
                self.diktatStopp(); self.diktatMelde(["fehler": "Das Mikrofon ließ sich nicht starten."])
            }
        }
    }

    func diktatStopp() {
        guard diktatMotor != nil || diktatAufgabe != nil else { return }
        diktatMotor?.stop(); diktatMotor?.inputNode.removeTap(onBus: 0); diktatMotor = nil
        diktatAnfrage?.endAudio(); diktatAnfrage = nil
        diktatAufgabe?.cancel(); diktatAufgabe = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Schickt Erlaubnisse und Daten an die Seite. Die Seite leitet sie an den Nova-Server weiter.
    func melde() async {
        var d: [String: Any] = ["stand": await standAlle(), "termine": termine(), "erinnerungen": await erinnerungen(),
                                "geraet": UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"]
        if let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, let n = Int(b) { d["app"] = n }
        if !Rufer.marken.isEmpty { d["push"] = Rufer.marken }   // damit Nova Mitteilungen schicken und anrufen kann   // für „Neue App-Fassung“
        if let o = await standort() { d["ort"] = o }
        await Dienst.shared.sende("/api/geraet", d)   // direkt an den Nova-Server
        guard let roh = try? JSONSerialization.data(withJSONObject: d), let text = String(data: roh, encoding: .utf8) else { return }
        await MainActor.run {
            guard self.istNova() else { return }
            _ = self.web?.evaluateJavaScript("window.novaZugriff && window.novaZugriff({art: 'stand', stand: \(text).stand})", completionHandler: nil)
        }
    }
}
