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
    var offen: [TresorOffen]?           // Zugänge, die für einen Auftrag gewünscht wurden und noch eingetragen werden müssen
}

/// Ein gewünschter Zugang. Der Link führt zur Eingabeseite; Ziele und Geheimnisse stehen hier nie.
struct TresorOffen: Decodable, Identifiable {
    var id: String
    var name: String
    var wofuer: String
    var recht: String
    var felder: String
    var link: String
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
    var auftraege: [TtsgAuftrag]?
}

/// Ein Auftrag „Beheben lassen“ zu einem Punkt der Prüfung. Der Server liefert die Liste mit dem ältesten zuerst.
struct TtsgAuftrag: Decodable, Identifiable {
    var id: String
    var gruppe: String?
    var text: String
    var zeit: String?
    var status: String                  // wartet, nicht_moeglich, erledigt
    var antwort: String?
}

/// Kurzfassung des Auftrags direkt am Punkt (nur bei Hinweisen und Fehlern).
struct TtsgPunktAuftrag: Decodable {
    var id: String
    var status: String                  // wartet, nicht_moeglich
    var antwort: String?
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
    var auftrag: TtsgPunktAuftrag?
    var id: String { status + text }
}

/// Verbindungen: welche KI und welcher Dienst worauf zugreifen darf (Rechteliste des Nova-Servers, nur Anzeige).
struct VerbindungenStand: Decodable {
    var knoten: [VerbindungKnoten]
}

struct VerbindungKnoten: Decodable, Identifiable {
    var id: String
    var name: String
    var symbol: String?
    var farbe: String?
    var art: String                     // ki, dienst
    var status: String                  // verbunden, geplant, nicht
    var text: String?
    var rechte: [VerbindungRecht]?
}

struct VerbindungRecht: Decodable {
    var was: String
    var recht: String                   // lesen, aendern, keins
}
