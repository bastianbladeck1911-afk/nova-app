import SwiftUI

// Beispieldaten aus dem Entwurf „Relief“. Sie stehen hier, bis Etappe 1 echte Daten vom Butler-Kern liefert.

struct Termin: Identifiable {
    let id = UUID()
    var von: Int        // Minuten seit Mitternacht
    var bis: Int
    var titel: String
    var ort: String
}

struct Erinnerung: Identifiable {
    let id = UUID()
    var titel: String
    var bis: String = ""
    var erledigt = false
}

struct Lampe: Identifiable {
    let id: String
    var kurz: String
    var an: Bool
    var hell: Int       // Prozent
    var farbe: Int      // Index in Lampenfarben
    var tv = false
}

struct Raum: Identifiable {
    var id: String { name }
    var name: String
    var info: String = ""
    var meldet = false  // oranger Punkt vor der Info (z. B. Bewegung)
    var halb = false    // zwei halbe Räume stehen nebeneinander
    var lampen: [Lampe]
}

struct Auftrag: Identifiable {
    enum Zustand { case laeuft, frage, geplant, fertig }
    let id: Int
    var titel: String
    var anteil: Double
    var zustand: Zustand
    var schritte: [String] = []
}

enum Lampenfarben {
    static let alle: [(name: String, rgb: SIMD3<Float>)] = [
        ("Warm", [1, 0.70, 0.40]), ("Weich", [1, 0.82, 0.62]), ("Tag", [0.92, 0.95, 1]), ("Glut", [1, 0.42, 0.22]),
        ("Rosa", [1, 0.45, 0.62]), ("Blau", [0.36, 0.58, 1]), ("Grün", [0.42, 0.95, 0.62]),
    ]
}

struct Szene: Identifiable {
    var id: String { name }
    var name: String
    var hell: [String: Int]     // Lampe → Helligkeit; „Alles aus“ ist leer
}

@Observable
final class Beispielwelt {
    var termine = [
        Termin(von: 600, bis: 660, titel: "Werkstatt", ort: "Reifenwechsel"),
        Termin(von: 810, bis: 870, titel: "Mittag mit Anna", ort: "Zuhause"),
        Termin(von: 1110, bis: 1200, titel: "Training", ort: "Sporttasche"),
    ]
    var erinnerungen = [
        Erinnerung(titel: "Paket abholen", bis: "bis 18:00"),
        Erinnerung(titel: "Rechnung Stadtwerke überweisen"),
        Erinnerung(titel: "Wasserfilter bestellen", erledigt: true),
    ]
    var raeume = [
        Raum(name: "Wohnen", info: "Bewegung vor 2 Min", meldet: true, lampen: [
            Lampe(id: "decke", kurz: "Decke", an: true, hell: 70, farbe: 1),
            Lampe(id: "sofa", kurz: "Sofa", an: true, hell: 45, farbe: 0),
            Lampe(id: "wand", kurz: "Wohnwand", an: false, hell: 60, farbe: 3),
            Lampe(id: "tv", kurz: "TV · Wohnzimmer", an: false, hell: 35, farbe: 5, tv: true),
        ]),
        Raum(name: "Essen", halb: true, lampen: [Lampe(id: "essen", kurz: "Essen", an: true, hell: 85, farbe: 1)]),
        Raum(name: "Küche", halb: true, lampen: [Lampe(id: "kueche", kurz: "Küche", an: false, hell: 100, farbe: 2)]),
        Raum(name: "Schlafen", info: "19,5 °C", lampen: [
            Lampe(id: "sdecke", kurz: "Deckenlampe", an: false, hell: 50, farbe: 1),
            Lampe(id: "go", kurz: "Go", an: false, hell: 30, farbe: 5),
        ]),
    ]
    let szenen = [
        Szene(name: "Gemütlich", hell: ["sofa": 40, "wand": 55, "essen": 30]),
        Szene(name: "Besuch hell", hell: ["decke": 100, "sofa": 80, "wand": 80, "essen": 100, "kueche": 100]),
        Szene(name: "Alles aus", hell: [:]),
    ]
    var auftraege = [
        Auftrag(id: 1, titel: "Zugverbindung nach Hamburg", anteil: 0.62, zustand: .laeuft,
                schritte: ["Fahrpläne für Samstag lesen", "Preise vergleichen", "Sitzplätze prüfen", "Vorschlag schreiben"]),
        Auftrag(id: 2, titel: "Winterreifen vergleichen", anteil: 0.75, zustand: .frage),
        Auftrag(id: 3, titel: "Steuerbelege sortieren", anteil: 0, zustand: .geplant),
    ]
    let wetter = "Trocken bis 16 Uhr, danach Regen"

    // Zuhause ------------------------------------------------------------
    var lampen: [Lampe] { raeume.flatMap { $0.lampen }.filter { !$0.tv } }
    var lichterAn: Int { lampen.filter { $0.an }.count }
    var hausStand: String { lichterAn == 0 ? "alle Lichter aus" : (lichterAn == 1 ? "1 Licht an" : "\(lichterAn) Lichter an") }
    var hausStandMitOrt: String {
        guard lichterAn > 0 else { return hausStand }
        var orte: [String] = []
        for r in raeume where r.lampen.contains(where: { $0.an && !$0.tv }) && !orte.contains(r.name) { orte.append(r.name) }
        return hausStand + " · " + orte.prefix(2).joined(separator: ", ") + (orte.count > 2 ? " …" : "")
    }

    func schalte(_ id: String) {
        for r in raeume.indices {
            for l in raeume[r].lampen.indices where raeume[r].lampen[l].id == id { raeume[r].lampen[l].an.toggle() }
        }
    }

    /// Eine Szene leuchtet nur, solange die Lampen genau so stehen; „Alles aus“ ist ein Befehl, kein Zustand.
    func szeneGilt(_ s: Szene) -> Bool {
        guard !s.hell.isEmpty else { return false }
        return lampen.allSatisfy { l in l.an == (s.hell[l.id] != nil) && (!l.an || l.hell == s.hell[l.id]) }
    }

    func stelle(_ s: Szene) {
        for r in raeume.indices {
            for l in raeume[r].lampen.indices {
                let id = raeume[r].lampen[l].id
                if raeume[r].lampen[l].tv { if s.hell.isEmpty { raeume[r].lampen[l].an = false }; continue }
                raeume[r].lampen[l].an = s.hell[id] != nil
                if let h = s.hell[id] { raeume[r].lampen[l].hell = h }
            }
        }
    }

    // Aufträge -----------------------------------------------------------
    var held: Auftrag? { auftraege.first { $0.zustand == .laeuft } ?? auftraege.first { $0.zustand == .frage } }
    var auftragsStand: String {
        let l = auftraege.filter { $0.zustand == .laeuft }.count, f = auftraege.filter { $0.zustand == .frage }.count
        var teile: [String] = []
        if l > 0 { teile.append(l == 1 ? "1 läuft" : "\(l) laufen") }
        if f > 0 { teile.append(f == 1 ? "1 wartet auf dich" : "\(f) warten auf dich") }
        return teile.isEmpty ? "nichts offen" : teile.joined(separator: " · ")
    }
    var wartetAufDich: Bool { auftraege.contains { $0.zustand == .frage } }
}

func uhrzeit(_ minuten: Int) -> String {
    String(format: "%02d:%02d", minuten / 60, minuten % 60)
}

func prozent(_ anteil: Double) -> String {
    "\(Int((anteil * 100).rounded())) %"
}
