// Der Stand der App: zeigt sofort den letzten bekannten Stand und frischt im Hintergrund auf.
// Termine und Erinnerungen kommen direkt aus dem iPhone (EventKit), wenn erlaubt – sonst vom Server.
import SwiftUI
import EventKit

struct ProjektListe: Codable { var projekte: [Projekt] }

@Observable @MainActor
final class NovaStand {
    var start: StartDaten
    var termine: [Termin] = []
    var erinnerungen: [Erinnerung] = []
    var projekte: [Projekt]
    var einstellungen: Einstellungen?
    var verbunden = true
    var hinweis: String?
    /// Was Nova gerade tut, worauf sie wartet und was fertig ist (Aktivitäten-Seite)
    var auftraege: [Auftrag] = []
    /// Geöffnete Projekte (damit die Aktivitäten-Seite direkt in einen Chat springen kann)
    var projektPfad: [Projekt] = []
    var aktivitaetOffen = false
    var zugriffStand: [String: String] = [:]
    private(set) var zuletzt: Date?

    init() {
        start = Ablage.lies("start", als: StartDaten.self) ?? StartDaten()
        projekte = Ablage.lies("projekte", als: ProjektListe.self)?.projekte ?? []
        termine = start.alle_termine ?? []
        erinnerungen = start.erinnerungen ?? []
        Task { await ladeKalender() }
    }

    /// Alles neu holen (beim Öffnen, beim Zurückkommen, beim Herunterziehen).
    func aktualisiere() async {
        async let s = Dienst.shared.hole("/api/start", als: StartDaten.self)
        async let p = Dienst.shared.hole("/api/projekte", als: ProjektListe.self)
        do {
            let (a, b) = try await (s, p)
            withAnimation(.smooth) { start = a; projekte = b.projekte; verbunden = true }
            Ablage.schreib("start", a); Ablage.schreib("projekte", b)
            zuletzt = Date()
        } catch {
            withAnimation { verbunden = false }
        }
        if await GeraeteAuftraege.abarbeiten() { }          // liegengebliebene Erinnerungen usw. nachholen
        await ladeKalender()
        if !Zeit.demo { Task.detached { await Zugriff.shared.melde() } }
    }

    func ladeAuftraege() async {
        guard !Zeit.demo, let l = try? await Dienst.shared.hole("/api/auftraege", als: AuftragListe.self) else { return }
        if l.auftraege != auftraege { withAnimation(.smooth) { auftraege = l.auftraege } }
        Live.shared.gleiche(l.auftraege)
    }
    var laeuftEtwas: Bool { auftraege.contains { $0.status == "laeuft" } }
    var offeneAktivitaet: Int { auftraege.filter { $0.status != "laeuft" }.count + (laeuftEtwas ? 1 : 0) }

    /// Projekt gesehen: Erledigtes verschwindet von der Aktivitäten-Seite.
    func gelesen(_ pid: String) async {
        struct Ok: Decodable { var ok: Bool }
        _ = try? await Dienst.shared.schicke("/api/projekte/\(pid)/gelesen", [:], als: Ok.self)
        await ladeAuftraege()
    }

    /// Antwort an Nova (z. B. Freigabe) ohne den Chat zu öffnen; die Arbeit läuft am Server weiter.
    func antworte(_ pid: String, _ text: String) {
        Task {
            do { for try await _ in Dienst.shared.strom("/api/projekte/\(pid)/nachricht", ["text": text]) {} } catch {}
            await ladeAuftraege()
        }
        Task { try? await Task.sleep(nanoseconds: 800_000_000); await ladeAuftraege() }
    }

    func oeffne(_ pid: String) {
        guard let p = projekte.first(where: { $0.id == pid }) else { return }
        projektPfad = [p]
    }

    func ladeEinstellungen() async {
        if let e = try? await Dienst.shared.hole("/api/einstellungen", als: Einstellungen.self) { einstellungen = e }
        zugriffStand = await Zugriff.shared.standAlle()
    }

    /// Termine und Erinnerungen direkt vom iPhone (frisch und bearbeitbar).
    func ladeKalender() async {
        guard !Zeit.demo else { termine = start.alle_termine ?? []; erinnerungen = start.erinnerungen ?? []; return }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            termine = Self.wandle(Zugriff.shared.termine(), als: [Termin].self) ?? termine
        } else { termine = start.alle_termine ?? [] }
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
            let roh = await Zugriff.shared.erinnerungen()
            let neu = Self.wandle(roh, als: [Erinnerung].self) ?? erinnerungen
            withAnimation(.smooth) { erinnerungen = neu.sorted { ($0.datum ?? .distantFuture) < ($1.datum ?? .distantFuture) } }
        } else { erinnerungen = start.erinnerungen ?? [] }
    }

    var darfKalender: Bool { !Zeit.demo && EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var darfErinnerungen: Bool { !Zeit.demo && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    // MARK: Erinnerungen bearbeiten

    func erledige(_ e: Erinnerung) {
        withAnimation(.smooth) { erinnerungen.removeAll { $0.id == e.id } }
        guard darfErinnerungen else { return }
        _ = Zugriff.shared.erinnerungAendern(["aktion": "erledigt", "id": e.id])
        Task { await Zugriff.shared.melde() }
    }

    func neueErinnerung(_ titel: String, faellig: Date? = nil) {
        let t = titel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        guard darfErinnerungen else {
            withAnimation(.smooth) { erinnerungen.append(Erinnerung(id: UUID().uuidString, titel: t, faellig: faellig.map(Zeit.iso), liste: nil)) }
            return
        }
        var d: [String: Any] = ["aktion": "neu", "titel": t]
        if let f = faellig { d["faellig"] = Zeit.iso(f) }
        let (ok, text) = Zugriff.shared.erinnerungAendern(d)
        if !ok { hinweis = text }
        Task { await ladeKalender() }
    }

    func aendere(_ e: Erinnerung, titel: String, faellig: Date?) {
        guard darfErinnerungen else { return }
        let (ok, text) = Zugriff.shared.erinnerungAendern(["aktion": "aendern", "id": e.id, "titel": titel, "faellig": faellig.map(Zeit.iso) ?? ""])
        if !ok { hinweis = text }
        Task { await ladeKalender() }
    }

    func loesche(_ e: Erinnerung) {
        withAnimation(.smooth) { erinnerungen.removeAll { $0.id == e.id } }
        guard darfErinnerungen else { return }
        _ = Zugriff.shared.erinnerungAendern(["aktion": "loeschen", "id": e.id])
    }

    private static func wandle<T: Decodable>(_ x: [[String: Any]], als: T.Type) -> T? {
        guard let d = try? JSONSerialization.data(withJSONObject: x) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    // MARK: Was gerade zählt (höchstens zwei Meldungen)

    var meldungen: [Meldung] {
        let jetzt = Zeit.jetzt(), h = Calendar.current.component(.hour, from: jetzt)
        var m: [Meldung] = []
        if let a = start.app_neu {
            m.append(Meldung(id: "app", symbol: "arrow.down.app.fill", farbe: .blue, titel: "Neue App-Fassung",
                             text: "Build \(a.build) ist in TestFlight", ziel: .app(a)))
        }
        let zeitig = termine.filter { !$0.istGanztags }
        if let b = zeitig.first(where: { $0.start > jetzt && $0.start.timeIntervalSince(jetzt) < 90 * 60 }) {
            let min = Int(b.start.timeIntervalSince(jetzt) / 60)
            m.append(Meldung(id: "bald" + b.id, symbol: "calendar.badge.clock", farbe: .orange, titel: "In \(min) Min.: \(b.titel)",
                             text: (b.ort ?? "").isEmpty ? "Beginnt um \(Zeit.uhr(b.start))" : b.ort!, ziel: .termin(b)))
        }
        if let l = zeitig.first(where: { $0.start <= jetzt && $0.schluss > jetzt }) {
            m.append(Meldung(id: "jetzt" + l.id, symbol: "dot.radiowaves.left.and.right", farbe: .green, titel: "Gerade: \(l.titel)",
                             text: "bis \(Zeit.uhr(l.schluss))", ziel: .termin(l)))
        }
        let ueber = erinnerungen.filter(\.ueberfaellig)
        if !ueber.isEmpty {
            let seit = ueber[0].datum.map { Zeit.relativ($0) } ?? ""
            m.append(Meldung(id: "ueber", symbol: "checklist", farbe: .orange,
                             titel: ueber.count == 1 ? "Überfällig: \(ueber[0].titel)" : "\(ueber.count) Erinnerungen überfällig",
                             text: ueber.count == 1 ? "Fällig \(seit)" : ueber.prefix(3).map(\.titel).joined(separator: ", "), ziel: .erinnerungen(ueber)))
        }
        if let w = start.wetter, h >= 5, h < 11, w.regen >= 60 {
            m.append(Meldung(id: "schirm", symbol: "umbrella.fill", farbe: .cyan, titel: "Schirm mitnehmen",
                             text: "Regenrisiko heute \(w.regen) %", ziel: .wetter(w)))
        }
        for w in start.wichtig where w.art == "warn" {
            m.append(Meldung(id: "srv" + w.titel, symbol: "exclamationmark.triangle.fill", farbe: .yellow, titel: w.titel, text: w.text, ziel: .server(w)))
        }
        return Array(m.prefix(2))
    }
}

struct Meldung: Identifiable, Hashable {
    enum Ziel: Hashable { case termin(Termin), erinnerungen([Erinnerung]), app(AppNeu), wetter(Wetter), server(Wichtig) }
    let id: String
    let symbol: String
    let farbe: Color
    let titel: String
    let text: String
    let ziel: Ziel
}
