// Nimmt Sprachaufnahmen (und Text) von der Apple Watch an, macht daraus Text und reicht ihn an Novas Eingang weiter.
// iOS weckt die App dafür im Hintergrund; sie muss nicht geöffnet sein.
import Foundation
import Speech
import UIKit
import WatchConnectivity

final class UhrEmpfang: NSObject, WCSessionDelegate {
    static let shared = UhrEmpfang()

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

    private func weiter(_ text: String) async -> [String: Any] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return ["ok": false, "fehler": "Ich habe nichts verstanden."] }
        struct Ok: Decodable { var ok: Bool }
        do {
            _ = try await Dienst.shared.schicke("/api/eingang", ["text": String(t.prefix(8000)), "quelle": "uhr"], als: Ok.self)
            return ["ok": true]
        } catch {
            return ["ok": false, "fehler": error.localizedDescription]
        }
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
            guard let t = await text(aus: kopie) else { melde("Ich habe nichts verstanden. Versuch es noch einmal.", fehler: true); return }
            let r = await weiter(t)
            if r["ok"] as? Bool == true { melde("„\(t.prefix(60))“ – Nova kümmert sich darum.") }
            else { melde((r["fehler"] as? String) ?? "Nova hat es nicht angenommen.", fehler: true) }
        }
    }

    // Text von der Uhr (falls einmal getippt)
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if message["art"] as? String == "wecken" {
            // Die Uhr hat gerade eine Aufnahme geschickt: wach bleiben, bis sie da und verarbeitet ist
            let aufgabe = UIApplication.shared.beginBackgroundTask(withName: "Nova-Uhr-Wecken")
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { UIApplication.shared.endBackgroundTask(aufgabe) }
            replyHandler(["ok": true])
            return
        }
        Task { replyHandler(await weiter(message["text"] as? String ?? "")) }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { _ = await weiter(userInfo["text"] as? String ?? "") }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
