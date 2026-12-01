// Dein Zuhause aus Home Assistant (der Nova-Server holt die Geräte über den Tresor).
// Fest gesperrt ist alles, was nach dem Nova-Server klingt – der Server lehnt das Schalten ab, die App zeigt ein Schloss.
import SwiftUI

struct HausGeraet: Codable, Identifiable, Hashable {
    var id: String; var art: String; var name: String; var zustand: String; var klasse: String
    var gruppe: Bool; var an: Bool; var erreichbar: Bool; var helligkeit: Int?; var wert: String?; var gesperrt: Bool
    var raumlicht: Bool?; var licht: LichtDaten?
    var istRaumlicht: Bool { raumlicht ?? false }
    /// Farbe, in der die Lampe gerade leuchtet (für Symbol und Kachel)
    var lichtfarbe: Color {
        guard art == "light", an, let l = licht else { return farbe }
        if let hs = l.hs, hs.count == 2, hs[1] > 8 { return Color(hue: hs[0] / 360, saturation: min(1, hs[1] / 100 * 0.9 + 0.1), brightness: 1) }
        if let k = l.kelvin { return LichtDaten.farbe(kelvin: k) }
        return .yellow
    }

    var symbol: String {
        switch art {
        case "light": return gruppe ? "lightbulb.2.fill" : "lightbulb.fill"
        case "switch": return "power"
        case "cover": return "blinds.vertical.closed"
        case "climate": return "thermometer.medium"
        case "fan": return "fan.fill"
        case "lock": return "lock.fill"
        case "media_player": return name.lowercased().contains("echo") || name.lowercased().contains("alexa") || name.lowercased().contains("überall") ? "hifispeaker.fill" : "tv.fill"
        case "sensor":
            switch klasse { case "temperature": return "thermometer.medium"; case "humidity": return "humidity.fill"
            case "illuminance": return "sun.max.fill"; case "power": return "bolt.fill"; default: return "sensor.fill" }
        case "binary_sensor":
            switch klasse { case "motion", "occupancy", "presence": return an ? "figure.walk.motion" : "figure.stand"
            case "door", "opening": return an ? "door.left.hand.open" : "door.left.hand.closed"
            case "window": return an ? "window.vertical.open" : "window.vertical.closed"; default: return "sensor.fill" }
        default: return "square.grid.2x2.fill"
        }
    }
    var farbe: Color {
        switch art { case "light": return .yellow; case "switch": return .green; case "climate": return .orange
        case "media_player": return .purple; case "cover": return .blue; default: return .cyan }
    }
    var schaltbar: Bool { ["light", "fan", "media_player", "cover"].contains(art) && !gesperrt && erreichbar }   // Schalter/Steckdosen nie
    var leuchtet: Bool { schaltbar && an }
    var zustandText: String {
        if gesperrt { return "Gesperrt" }
        if !erreichbar { return "Keine Antwort" }
        switch art {
        case "light": return an ? (helligkeit.map { "\($0) %" } ?? "An") : "Aus"
        case "switch", "fan": return an ? "An" : "Aus"
        case "cover": return zustand == "open" ? "Offen" : zustand == "closed" ? "Geschlossen" : zustand
        case "media_player": return zustand == "playing" ? (wert ?? "Spielt") : zustand == "off" ? "Aus" : zustand == "idle" ? "Bereit" : zustand.capitalized
        case "sensor": return (wert ?? zustand).replacingOccurrences(of: ".", with: ",")
        case "binary_sensor":
            switch klasse { case "motion", "occupancy", "presence": return an ? "Bewegung" : "Ruhig"; default: return an ? "Offen" : "Geschlossen" }
        case "climate": return wert ?? zustand
        default: return zustand
        }
    }
}
struct LichtDaten: Codable, Hashable {
    var farbe: Bool; var weiss: Bool; var hs: [Double]?; var kelvin: Int?; var kmin: Int; var kmax: Int
    /// Ungefähre Farbe einer Weißlicht-Temperatur (warm = orange, kalt = bläulich)
    static func farbe(kelvin k: Int) -> Color {
        let t = max(0, min(1, Double(k - 2200) / 4300))
        return Color(red: 1, green: 0.72 + 0.26 * t, blue: 0.38 + 0.6 * t)
    }
}
struct HausRaum: Codable, Identifiable, Hashable { var name: String; var temperatur: String?; var geraete: [HausGeraet]; var id: String { name } }
struct HausSzene: Codable, Identifiable, Hashable { var id: String; var name: String; var raum: String; var zuletzt: String? }
struct HausTuer: Codable, Hashable { var name: String; var zuletzt: String?; var batterie: String?; var oeffnen: Bool; var id: String?; var eingerichtet: Bool }
struct HausDaten: Codable {
    var raeume: [HausRaum]; var szenen: [HausSzene]; var tuer: HausTuer?; var letzte_szene: HausSzene?
    /// Gruppe „Wohnung“ (alle Lampen) für Alle an / Alle aus
    var wohnung: HausGeraet? { raeume.first { $0.name == "Weitere Geräte" }?.geraete.first { $0.art == "light" && $0.gruppe } }
    var temperatur: String? { raeume.compactMap(\.temperatur).first }
}

@MainActor
final class Haus: ObservableObject {
    static let shared = Haus()
    @Published var daten: HausDaten? = Ablage.lies("haus", als: HausDaten.self)
    @Published var fehler: String?

    /// Nach eigenem Tippen kurz keine Server-Stände übernehmen, die älter als der Tipp sein könnten (kein Zurückspringen).
    private var letzteEigene = Date.distantPast

    func lade() async {
        do {
            let d = try await Dienst.shared.hole("/api/haus", als: HausDaten.self)
            if Date().timeIntervalSince(letzteEigene) < 0.8 { return }
            if d.raeume != daten?.raeume || d.szenen != daten?.szenen || d.tuer != daten?.tuer { withAnimation(.smooth(duration: 0.25)) { daten = d } }
            fehler = nil
            Ablage.schreib("haus", d)
        } catch { fehler = error.localizedDescription }
    }

    func schalte(_ g: HausGeraet, aktion: String = "umschalten", wert: Any? = nil) {
        guard g.schaltbar else { return }
        if aktion == "umschalten" { aendere(g.id) { $0.an.toggle() } }               // sofort zeigen, Server bestätigt
        if aktion == "helligkeit", let h = wert as? Int { aendere(g.id) { $0.helligkeit = h; $0.an = true } }
        if aktion == "farbe", let hs = wert as? [Double] { aendere(g.id) { $0.an = true; $0.licht?.hs = hs; $0.licht?.kelvin = nil } }
        if aktion == "farbtemperatur", let k = wert as? Int { aendere(g.id) { $0.an = true; $0.licht?.kelvin = k; $0.licht?.hs = nil } }
        letzteEigene = Date()
        Task { await sende(["id": g.id, "aktion": aktion, "wert": wert ?? NSNull()]) }
    }

    func szene(_ s: HausSzene) { Task { await sende(["id": s.id, "aktion": "an"]) } }

    // MARK: Haustür
    @Published var tuerMeldung: String?
    @Published var tuerOffen = 0                           // zählt hoch bei Erfolg (Vibration)

    /// Face ID → Unterschrift aus dem Sicherheitschip → Nova-Server → Tresor prüft → Tür auf.
    func oeffneTuer() async {
        guard let id = daten?.tuer?.id else { tuerMeldung = "Kein Türöffner gefunden."; return }
        do {
            let zeit = Int(Date().timeIntervalSince1970)
            let sig = try await TuerSchluessel.unterschreibe(id, zeit: zeit)
            struct Ok: Decodable { var ok: Bool }
            _ = try await Dienst.shared.schicke("/api/tuer/oeffnen", ["zeit": zeit, "signatur": sig], als: Ok.self)
            tuerOffen += 1
            tuerMeldung = "Tür ist offen."
        } catch {
            tuerMeldung = error.localizedDescription
        }
    }

    /// Einmalig: Schlüssel im Sicherheitschip erzeugen und anmelden. Gibt den Prüfcode zurück.
    func richteTuerEin() async throws -> String {
        let pub = try TuerSchluessel.oeffentlich()
        struct Code: Decodable { var pruefcode: String }
        return try await Dienst.shared.schicke("/api/tuer/schluessel", ["pub": pub], als: Code.self).pruefcode
    }

    private func sende(_ d: [String: Any]) async {
        do {
            let neu = try await Dienst.shared.schicke("/api/haus/schalten", d, als: HausDaten.self)
            if neu.raeume != daten?.raeume { withAnimation(.smooth(duration: 0.25)) { daten = neu } }
            fehler = nil
        } catch {
            fehler = error.localizedDescription
            await lade()
        }
    }

    private func aendere(_ id: String, _ f: (inout HausGeraet) -> Void) {
        guard var d = daten else { return }
        for r in d.raeume.indices { for i in d.raeume[r].geraete.indices where d.raeume[r].geraete[i].id == id { f(&d.raeume[r].geraete[i]) } }
        withAnimation(.smooth(duration: 0.2)) { daten = d }
    }
}
