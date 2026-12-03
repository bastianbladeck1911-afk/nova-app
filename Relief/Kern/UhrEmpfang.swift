import Foundation
import Speech
import UIKit
import WatchConnectivity

/// Nimmt Sprachaufnahmen von der Uhr an, macht daraus Text (auf dem iPhone) und gibt ihn an Nova.
/// Die Uhr bekommt die Kurzbestätigung zurück: „Licht aus“, „Freitag 17 Uhr: Pflanzen gießen“, „läuft“.
final class UhrEmpfang: NSObject, WCSessionDelegate {
    static let shared = UhrEmpfang()
    /// Reicht den Text an Nova weiter und liefert die Kurzbestätigung.
    var eingabe: ((String) async -> String)?

    func starte() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func melde(_ t: String, fehler: Bool = false) {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        s.sendMessage(["stand": t, "fehler": fehler], replyHandler: nil, errorHandler: nil)
    }

    private func weiter(_ text: String) async -> (ok: Bool, kurz: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return (false, "Ich habe nichts verstanden.") }
        if let eingabe { return (true, await eingabe(t)) }
        // Die App ist nur im Hintergrund geweckt worden: direkt an den Kern
        do {
            let a = try await Verbindung.schicke("eingabe", ["text": String(t.prefix(2000)), "quelle": "uhr"], als: KernAntwort.self, frist: 25)
            if a.art == "termin" || a.art == "erinnerung" { return (true, await MainActor.run { UhrEmpfang.trageEin(a) }) }
            return (true, a.kurz ?? "läuft")
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? "Nova ist gerade nicht erreichbar.")
        }
    }

    @MainActor
    private static func trageEin(_ a: KernAntwort) -> String {
        let leser = ISO8601DateFormatter()
        leser.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        leser.timeZone = .current
        let wann = a.wann.flatMap { leser.date(from: $0) }
        let titel = a.titel ?? "Ohne Titel"
        let ok = a.art == "termin" && wann != nil
            ? Kalender.shared.legeTerminAn(titel: titel, von: wann!, bis: a.bis.flatMap { leser.date(from: $0) })
            : Kalender.shared.legeErinnerungAn(titel: titel, wann: wann)
        return ok ? (a.kurz ?? titel) : "Öffne Nova einmal am iPhone und erlaube Kalender und Erinnerungen."
    }

    /// Sprache zu Text (Deutsch, wenn möglich direkt auf dem iPhone).
    private func text(aus datei: URL) async -> String? {
        if SFSpeechRecognizer.authorizationStatus() != .authorized {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in SFSpeechRecognizer.requestAuthorization { _ in c.resume() } }
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), erkenner.isAvailable else { return nil }
        let anfrage = SFSpeechURLRecognitionRequest(url: datei)
        if erkenner.supportsOnDeviceRecognition { anfrage.requiresOnDeviceRecognition = true }
        anfrage.shouldReportPartialResults = false
        return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            var fertig = false
            erkenner.recognitionTask(with: anfrage) { e, f in
                guard !fertig else { return }
                if let e, e.isFinal { fertig = true; c.resume(returning: e.bestTranscription.formattedString) }
                else if f != nil { fertig = true; c.resume(returning: nil) }
            }
        }
    }

    // Sprachaufnahme von der Uhr
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Die Datei verschwindet, sobald diese Methode endet: vorher in Sicherheit bringen
        let kopie = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        guard (try? FileManager.default.copyItem(at: file.fileURL, to: kopie)) != nil else { return }
        let aufgabe = UIApplication.shared.beginBackgroundTask(withName: "Nova-Uhr")
        Task {
            defer { try? FileManager.default.removeItem(at: kopie); UIApplication.shared.endBackgroundTask(aufgabe) }
            melde("Verstehe …")
            await Kalender.shared.bitte()
            guard let t = await text(aus: kopie) else { melde("Ich habe nichts verstanden. Versuch es noch einmal.", fehler: true); return }
            let r = await weiter(t)
            melde(String(r.kurz.prefix(120)), fehler: !r.ok)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if message["art"] as? String == "wecken" {
            // Die Uhr hat gerade eine Aufnahme geschickt: wach bleiben, bis sie da und verarbeitet ist
            let aufgabe = UIApplication.shared.beginBackgroundTask(withName: "Nova-Uhr-Wecken")
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { UIApplication.shared.endBackgroundTask(aufgabe) }
            replyHandler(["ok": true])
            return
        }
        Task {
            let r = await weiter(message["text"] as? String ?? "")
            replyHandler(["ok": r.ok, "kurz": r.kurz])
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
