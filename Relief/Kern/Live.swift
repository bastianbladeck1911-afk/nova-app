import ActivityKit
import Foundation

/// Live-Aktivität „Nova arbeitet“: Der Server startet sie per Push (auch bei geschlossener App) und schickt jeden Schritt.
/// Läuft die App, hält sie die Anzeige zusätzlich selbst aktuell. Die Marken dafür gehen an den Kern.
@MainActor
final class Live {
    static let shared = Live()
    private var beobachtet = Set<String>()

    func starte() {
        guard Verbindung.eingerichtet, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        Task {                                              // Marke zum Starten per Push
            for await marke in Activity<NovaArbeitAttributes>.pushToStartTokenUpdates {
                Meldungen.shared.merke(marke, art: "livestart")
            }
        }
        Task {                                              // neu gestartete Aktivitäten (auch vom Server) beobachten
            for await a in Activity<NovaArbeitAttributes>.activityUpdates { beobachte(a) }
        }
        for a in Activity<NovaArbeitAttributes>.activities { beobachte(a) }
    }

    /// App ist offen: Fertiges, Fehler und Fragen sieht Basti jetzt hier – die Karte vom Sperrbildschirm nehmen.
    func raeumeAuf() {                  // „nicht aktiv“ schließt veraltete Karten ein, die nie ein Ende bekamen
        for a in Activity<NovaArbeitAttributes>.activities where a.activityState != .active || a.content.state.status != "laeuft" {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func beobachte(_ a: Activity<NovaArbeitAttributes>) {
        guard !beobachtet.contains(a.id) else { return }
        beobachtet.insert(a.id)
        Task {
            for await marke in a.pushTokenUpdates {         // Marke für Fortschritt und Ende
                let hex = marke.map { String(format: "%02x", $0) }.joined()
                _ = try? await Verbindung.schicke("live", ["aid": a.attributes.aid, "marke": hex], als: KernOk.self)
            }
        }
    }

    /// Während die App offen ist: Anzeige mit dem aktuellen Stand abgleichen (falls ein Push fehlt).
    func gleiche(_ auftraege: [Auftrag]) {
        for a in Activity<NovaArbeitAttributes>.activities {
            guard let x = auftraege.first(where: { $0.id == a.attributes.aid }) else { continue }
            let status = x.zustand == .laeuft ? "laeuft" : x.zustand == .frage ? "wartet" : x.zustand == .fehler ? "fehler" : "erledigt"
            let kurz = x.frage?.text ?? (x.ergebnis.isEmpty ? nil : String(x.ergebnis.prefix(200)))     // Live-Aktivitäten dürfen nur klein sein
            let neu = NovaArbeitAttributes.ContentState(stand: x.stand, status: status, ergebnis: kurz,
                                                        prozent: x.zustand == .laeuft ? Int((x.anteil * 100).rounded()) : nil)
            guard neu != a.content.state else { continue }
            Task {
                if x.zustand == .laeuft { await a.update(ActivityContent(state: neu, staleDate: nil)) }
                else { await a.end(ActivityContent(state: neu, staleDate: nil), dismissalPolicy: .immediate) }       // die App ist offen
            }
        }
    }
}
