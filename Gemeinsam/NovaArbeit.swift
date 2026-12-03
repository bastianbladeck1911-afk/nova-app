// Gemeinsam für App und Widget: was die Live-Aktivität „Nova arbeitet“ anzeigt.
// Die Feldnamen müssen zum Nova-Server passen (er schickt Start, Fortschritt und Ende per Push).
import ActivityKit
import Foundation

struct NovaArbeitAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var stand: String          // aktueller Schritt
        var status: String         // laeuft | wartet | erledigt | fehler
        var ergebnis: String?      // ein Satz, wenn fertig oder Frage offen
        var prozent: Int? = nil    // Fortschritt 0…100, solange gearbeitet wird
    }
    var projekt: String
    var auftrag: String
    var pid: String
    var aid: String                // Auftrags-Kennung des Servers
}
