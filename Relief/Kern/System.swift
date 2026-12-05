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
