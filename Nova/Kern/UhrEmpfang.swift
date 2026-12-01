// Nimmt Nachrichten von der Apple Watch an und reicht sie an Novas Eingang weiter.
// iOS weckt die App dafür im Hintergrund; sie muss nicht geöffnet sein.
import Foundation
import WatchConnectivity

final class UhrEmpfang: NSObject, WCSessionDelegate {
    static let shared = UhrEmpfang()

    func starte() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func reiche(_ d: [String: Any]) async -> [String: Any] {
        guard d["art"] as? String == "eingang", let text = d["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ["ok": false, "fehler": "Leere Nachricht."] }
        struct Ok: Decodable { var ok: Bool }
        do {
            _ = try await Dienst.shared.schicke("/api/eingang", ["text": String(text.prefix(8000)), "quelle": "uhr"], als: Ok.self)
            return ["ok": true]
        } catch {
            return ["ok": false, "fehler": error.localizedDescription]
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { replyHandler(await reiche(message)) }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { _ = await reiche(userInfo) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
