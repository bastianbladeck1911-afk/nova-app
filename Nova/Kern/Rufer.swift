// Nova meldet sich von selbst: Mitteilungen (bei Fragen mit Antwort-Knöpfen, auch auf der Uhr) und – bei Fragen – ein echter Anruf.
// Beim Anruf liest Nova die Frage vor und hört deine Antwort; die geht an den Nova-Server, Nova arbeitet weiter.
import Foundation
import UIKit
import UserNotifications
import PushKit
import CallKit
import AVFoundation
import Speech

final class Rufer: NSObject, UNUserNotificationCenterDelegate, PKPushRegistryDelegate, CXProviderDelegate, AVSpeechSynthesizerDelegate {
    static let shared = Rufer()

    private let anrufe: CXProvider = {
        let k = CXProviderConfiguration()
        k.supportsVideo = false
        k.maximumCallsPerCallGroup = 1
        k.supportedHandleTypes = [.generic]
        k.includesCallsInRecents = false
        return CXProvider(configuration: k)
    }()
    private let lenker = CXCallController()
    private var voip: PKPushRegistry?
    private var laufend: (id: UUID, pid: String, frage: String, optionen: [String])?
    private let stimme = AVSpeechSynthesizer()
    private var nachDemSprechen: (() -> Void)?
    private var motor: AVAudioEngine?
    private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    private var aufgabe: SFSpeechRecognitionTask?
    private var gehoert = ""
    private var stille: Timer?
    private var abgeschickt = false

    static var marken: [String: String] {
        var d: [String: String] = [:]
        if let a = UserDefaults.standard.string(forKey: "nova.push.apns") { d["apns"] = a }
        if let v = UserDefaults.standard.string(forKey: "nova.push.voip") { d["voip"] = v }
        if let l = UserDefaults.standard.string(forKey: "nova.push.livestart") { d["livestart"] = l }
        return d
    }

    // MARK: Start

    func starte() {
        let z = UNUserNotificationCenter.current()
        z.delegate = self
        let ja = UNNotificationAction(identifier: "JA", title: "Ja", options: [])
        let nein = UNNotificationAction(identifier: "NEIN", title: "Nein", options: [.destructive])
        let frei = UNTextInputNotificationAction(identifier: "TEXT", title: "Antworten …", options: [], textInputButtonTitle: "Senden", textInputPlaceholder: "Deine Antwort an Nova")
        z.setNotificationCategories([
            UNNotificationCategory(identifier: "FRAGE_JA_NEIN", actions: [ja, nein, frei], intentIdentifiers: []),
            UNNotificationCategory(identifier: "FRAGE", actions: [frei], intentIdentifiers: []),
            UNNotificationCategory(identifier: "NOVA", actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: "KLINGEL", actions: [UNNotificationAction(identifier: "TUER", title: "Tür öffnen",
                                                                                              options: [.authenticationRequired, .foreground])], intentIdentifiers: []),
        ])
        DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        let r = PKPushRegistry(queue: .main)
        r.delegate = self
        r.desiredPushTypes = [.voIP]
        voip = r
        anrufe.setDelegate(self, queue: nil)
        stimme.delegate = self
    }

    func merkeMarke(_ daten: Data, art: String) {
        let hex = daten.map { String(format: "%02x", $0) }.joined()
        guard UserDefaults.standard.string(forKey: "nova.push.\(art)") != hex else { return }
        UserDefaults.standard.set(hex, forKey: "nova.push.\(art)")
        Task { await Zugriff.shared.melde() }               // neue Marke gleich an den Nova-Server
    }

    // MARK: Mitteilungen

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler fertig: @escaping (UNNotificationPresentationOptions) -> Void) {
        fertig([.banner, .sound, .list])
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive antwort: UNNotificationResponse, withCompletionHandler fertig: @escaping () -> Void) {
        let info = antwort.notification.request.content.userInfo
        if antwort.actionIdentifier == "TUER" || (info["art"] as? String == "klingel") {      // Klingel: Zuhause öffnen, ggf. Tür mit Face ID
            NotificationCenter.default.post(name: .novaKlingel, object: antwort.actionIdentifier == "TUER")
            fertig(); return
        }
        guard let pid = info["pid"] as? String else { fertig(); return }
        var text: String?
        switch antwort.actionIdentifier {
        case "JA": text = (info["optionen"] as? [String])?.first(where: { $0.lowercased().hasPrefix("ja") }) ?? "Ja"
        case "NEIN": text = (info["optionen"] as? [String])?.first(where: { $0.lowercased().hasPrefix("nein") }) ?? "Nein"
        case "TEXT": text = (antwort as? UNTextInputNotificationResponse)?.userText
        default:                                             // Mitteilung angetippt: Projekt öffnen
            NotificationCenter.default.post(name: .novaOeffneProjekt, object: pid)
        }
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { fertig(); return }
        Task { await Self.antworte(pid, t, quelle: "mitteilung"); fertig() }
    }

    static func antworte(_ pid: String, _ text: String, quelle: String) async {
        struct Ok: Decodable { var ok: Bool }
        _ = try? await Dienst.shared.schicke("/api/projekte/\(pid)/antwort", ["text": text, "quelle": quelle], als: Ok.self)
    }

    // MARK: Anruf-Push (VoIP)

    func pushRegistry(_ r: PKPushRegistry, didUpdate zug: PKPushCredentials, for typ: PKPushType) { merkeMarke(zug.token, art: "voip") }

    func pushRegistry(_ r: PKPushRegistry, didReceiveIncomingPushWith push: PKPushPayload, for typ: PKPushType, completion: @escaping () -> Void) {
        let d = push.dictionaryPayload
        let pid = d["pid"] as? String ?? "", name = d["name"] as? String ?? "Nova"
        let id = UUID()
        laufend = (id, pid, d["frage"] as? String ?? "Nova hat eine Frage.", d["optionen"] as? [String] ?? [])
        let u = CXCallUpdate()
        u.remoteHandle = CXHandle(type: .generic, value: "Nova")
        u.localizedCallerName = name
        u.hasVideo = false
        u.supportsHolding = false; u.supportsGrouping = false; u.supportsDTMF = false
        // Apple verlangt: jeder Anruf-Push meldet sofort einen Anruf
        anrufe.reportNewIncomingCall(with: id, update: u) { _ in completion() }
    }

    // MARK: Anruf: Frage vorlesen, Antwort hören

    func providerDidReset(_ p: CXProvider) { beende() }

    func provider(_ p: CXProvider, perform a: CXAnswerCallAction) {
        // wie ein Telefonat: Hörmuschel am Ohr (oder AirPods), nicht Lautsprecher
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP])
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.none)
        a.fulfill()
    }

    func provider(_ p: CXProvider, perform a: CXEndCallAction) { beende(); a.fulfill() }

    func provider(_ p: CXProvider, didActivate s: AVAudioSession) {
        guard let l = laufend else { return }
        var satz = "Hallo Basti, hier ist Nova. " + l.frage
        if !l.optionen.isEmpty { satz += " Du kannst sagen: " + l.optionen.joined(separator: ", oder ") + "." }
        sprich(satz) { [weak self] in self?.hoere() }
    }

    func provider(_ p: CXProvider, didDeactivate s: AVAudioSession) { stoppeHoeren() }

    private func sprich(_ t: String, dann: @escaping () -> Void) {
        nachDemSprechen = dann
        let u = AVSpeechUtterance(string: t)
        u.voice = Self.besteStimme
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        stimme.speak(u)
    }

    /// Die natürlichste installierte deutsche Stimme (Premium vor Erweitert vor Standard).
    static var besteStimme: AVSpeechSynthesisVoice? {
        let deutsch = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("de") }
        return deutsch.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "de-DE")
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let d = nachDemSprechen; nachDemSprechen = nil; d?()
    }

    private func hoere() {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), erkenner.isAvailable else {
            sprich("Ich kann dich gerade nicht verstehen. Die Frage steht in der App.") { [weak self] in self?.legeAuf() }; return
        }
        let anf = SFSpeechAudioBufferRecognitionRequest()
        anf.shouldReportPartialResults = true
        if erkenner.supportsOnDeviceRecognition { anf.requiresOnDeviceRecognition = true }
        let m = AVAudioEngine()
        let ein = m.inputNode
        ein.installTap(onBus: 0, bufferSize: 1024, format: ein.outputFormat(forBus: 0)) { b, _ in anf.append(b) }
        do { m.prepare(); try m.start() } catch { legeAuf(); return }
        motor = m; anfrage = anf; gehoert = ""; abgeschickt = false
        aufgabe = erkenner.recognitionTask(with: anf) { [weak self] e, _ in
            guard let self, let e else { return }
            DispatchQueue.main.async {
                guard !self.abgeschickt, self.motor != nil else { return }      // nach dem Absenden nichts mehr annehmen
                self.gehoert = e.bestTranscription.formattedString
                self.stille?.invalidate()
                self.stille = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in self?.fertigGehoert() }
            }
        }
        stille = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in self?.fertigGehoert() }
    }

    private func fertigGehoert() {
        guard !abgeschickt else { return }
        abgeschickt = true
        stille?.invalidate()
        let t = gehoert.trimmingCharacters(in: .whitespacesAndNewlines)
        stoppeHoeren()
        guard let l = laufend, !t.isEmpty else {
            sprich("Ich habe nichts gehört. Die Frage wartet in der App auf dich.") { [weak self] in self?.legeAuf() }; return
        }
        Task { await Self.antworte(l.pid, t, quelle: "anruf") }
        sprich("Alles klar: \(t). Ich mache weiter.") { [weak self] in self?.legeAuf() }
    }

    private func stoppeHoeren() {
        motor?.stop(); motor?.inputNode.removeTap(onBus: 0); motor = nil
        anfrage?.endAudio(); anfrage = nil
        aufgabe?.cancel(); aufgabe = nil
    }

    private func legeAuf() {
        guard let l = laufend else { return }
        lenker.request(CXTransaction(action: CXEndCallAction(call: l.id))) { _ in }
    }

    private func beende() {
        stille?.invalidate(); stoppeHoeren(); stimme.stopSpeaking(at: .immediate); laufend = nil
    }
}

extension Notification.Name {
    static let novaOeffneProjekt = Notification.Name("novaOeffneProjekt")
    static let novaKlingel = Notification.Name("novaKlingel")
}

/// App-Delegat nur für die Push-Marke (SwiftUI hat dafür keinen eigenen Weg).
final class NovaAppDelegat: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Rufer.shared.starte()
        Task { @MainActor in Live.shared.starte() }        // Nova in der Dynamic Island
        return true
    }
    func application(_ a: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken t: Data) { Rufer.shared.merkeMarke(t, art: "apns") }
    func application(_ a: UIApplication, didFailToRegisterForRemoteNotificationsWithError e: Error) {}

    /// Stiller Push vom Nova-Server: Aufträge fürs iPhone abholen (z. B. Erinnerung anlegen)
    func application(_ a: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any],
                     fetchCompletionHandler fertig: @escaping (UIBackgroundFetchResult) -> Void) {
        Task {
            if info["nova"] as? String == "sync" {          // etwas hat sich geändert (anderes Gerät, Nova fertig): neu laden
                await MainActor.run { NotificationCenter.default.post(name: .novaSync, object: nil) }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                fertig(.newData); return
            }
            let neu = await GeraeteAuftraege.abarbeiten()
            fertig(neu ? .newData : .noData)
        }
    }
}

extension Notification.Name {
    /// Der Nova-Server meldet eine Änderung: alle Ansichten frischen sich auf (Geräte bleiben synchron).
    static let novaSync = Notification.Name("novaSync")
}
