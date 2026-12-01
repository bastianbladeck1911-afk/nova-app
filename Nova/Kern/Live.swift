// Live-Aktivität „Nova arbeitet“: der Server startet sie per Push (auch bei geschlossener App) und schickt jeden Schritt;
// läuft die App, hält sie die Anzeige zusätzlich selbst aktuell. Marken (Tokens) gehen an den Nova-Server.
import ActivityKit
import Foundation

@MainActor
final class Live {
    static let shared = Live()
    private var beobachtet = Set<String>()

    /// Basti 01.12.2026: keine Live-Anzeige mehr. Noch laufende werden beendet, neue nicht angemeldet.
    static let aktiv = false

    func starte() {
        if !Self.aktiv {
            UserDefaults.standard.removeObject(forKey: "nova.push.livestart")
            for a in Activity<NovaArbeitAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        Task {                                              // Marke zum Starten per Push
            for await marke in Activity<NovaArbeitAttributes>.pushToStartTokenUpdates {
                let hex = marke.map { String(format: "%02x", $0) }.joined()
                if UserDefaults.standard.string(forKey: "nova.push.livestart") != hex {
                    UserDefaults.standard.set(hex, forKey: "nova.push.livestart")
                    await Zugriff.shared.melde()
                }
            }
        }
        Task {                                              // neu gestartete Aktivitäten (auch vom Server) beobachten
            for await a in Activity<NovaArbeitAttributes>.activityUpdates { beobachte(a) }
        }
        for a in Activity<NovaArbeitAttributes>.activities { beobachte(a) }
    }

    private func beobachte(_ a: Activity<NovaArbeitAttributes>) {
        guard !beobachtet.contains(a.id) else { return }
        beobachtet.insert(a.id)
        Task {
            for await marke in a.pushTokenUpdates {         // Marke für Fortschritt und Ende an den Server
                let hex = marke.map { String(format: "%02x", $0) }.joined()
                struct Ok: Decodable { var ok: Bool }
                _ = try? await Dienst.shared.schicke("/api/live", ["aid": a.attributes.aid, "marke": hex], als: Ok.self)
            }
        }
    }

    /// Während die App offen ist: Anzeige mit dem aktuellen Stand abgleichen (falls ein Push fehlt).
    func gleiche(_ auftraege: [Auftrag]) {
        guard Self.aktiv, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for a in Activity<NovaArbeitAttributes>.activities {
            guard let x = auftraege.first(where: { $0.id == a.attributes.aid }) else { continue }
            let neu = NovaArbeitAttributes.ContentState(stand: x.stand ?? "", status: x.status, ergebnis: x.frage?.text ?? x.ergebnis)
            guard neu != a.content.state else { continue }
            Task {
                if x.status == "laeuft" { await a.update(ActivityContent(state: neu, staleDate: nil)) }
                else { await a.end(ActivityContent(state: neu, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(x.status == "wartet" ? 3600 : 600))) }
            }
        }
    }
}
