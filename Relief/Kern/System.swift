import Foundation

/// Übersicht und Tresor des Nova-Servers. Nur lesend; alle Texte kommen vom Server, damit sie ohne neuen Bau änderbar sind.
struct SystemStand: Decodable {
    var zeit: String
    var zeilen: [SystemZeile]
}

struct SystemZeile: Decodable, Identifiable {
    var id: String
    var status: String                  // gut, kaputt, offen, unbekannt
    var unter: String
    var wort: String
    var name: String?
    var farbe: String?
    var symbol: String?
    var wofuer: String?
    var ausfall: String?
    var tun: String?
}

struct TresorStand: Decodable {
    var fehler: Bool
    var zugaenge: [TresorZugang]
}

/// Nur öffentliche Angaben: Geheimnisse gibt der Tresor nicht heraus.
struct TresorZugang: Decodable, Identifiable {
    var id: String
    var name: String
    var symbol: String?
    var farbe: String?
    var wofuer: String
    var darf: String
    var zuletzt: String
    var warnung: String
    var ziele: Int
}

/// Prüfung der TTSG-Website (Skript auf dem Nova-Server, nur lesend). Texte und Ergebnis kommen vom Server.
struct TtsgStand: Decodable {
    var laeuft: Bool
    var ergebnis: TtsgErgebnis?
    var adresse: String?
}

struct TtsgErgebnis: Decodable {
    var zeit: String
    var dauer: Int
    var seiten: Int
    var zahl: TtsgZahl
    var gesamt: String                  // gut, warn, schlecht
    var gruppen: [TtsgGruppe]
    var nicht_geprueft: [String]
}

struct TtsgZahl: Decodable {
    var gut: Int
    var warn: Int
    var schlecht: Int
}

struct TtsgGruppe: Decodable, Identifiable {
    var name: String
    var punkte: [TtsgPunkt]
    var id: String { name }
}

struct TtsgPunkt: Decodable, Identifiable {
    var status: String                  // gut, warn, schlecht
    var text: String
    var hilfe: String?
    var id: String { status + text }
}
