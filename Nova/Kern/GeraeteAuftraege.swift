// Aufträge, die nur das iPhone erledigen kann (z. B. „Erinnerung um 19 Uhr“ in Apples Erinnerungen anlegen).
// Nova legt sie am Server ab und weckt die App still; sonst holt die App sie beim nächsten Öffnen.
import Foundation

struct GeraeteAuftrag: Decodable { var id: String; var art: String; var daten: [String: String] }
struct GeraeteAuftragListe: Decodable { var auftraege: [GeraeteAuftrag] }

enum GeraeteAuftraege {
    private static var laeuft = false

    @discardableResult
    static func abarbeiten() async -> Bool {
        guard !Zeit.demo, !laeuft else { return false }
        laeuft = true; defer { laeuft = false }
        guard let l = try? await Dienst.shared.hole("/api/geraete-auftraege", als: GeraeteAuftragListe.self), !l.auftraege.isEmpty else { return false }
        for a in l.auftraege {
            var ok = false, meldung = "Unbekannter Auftrag"
            var ergebnis: [[String: Any]]? = nil
            if a.art == "datei" {
                let e = await Dateien.ausfuehren(id: a.id, daten: a.daten)
                (ok, meldung, ergebnis) = (e.ok, e.meldung, e.daten)
            }
            if a.art == "erinnerung" {
                var d: [String: Any] = ["aktion": "neu", "titel": a.daten["titel"] ?? ""]
                if let f = a.daten["faellig"], !f.isEmpty { d["faellig"] = f }
                (ok, meldung) = Zugriff.shared.erinnerungAendern(d)
            }
            struct Ok: Decodable { var ok: Bool }
            var antwort: [String: Any] = ["ok": ok, "meldung": meldung]
            if let ergebnis { antwort["ergebnis"] = ergebnis }
            _ = try? await Dienst.shared.schicke("/api/geraete-auftraege/\(a.id)/erledigt", antwort, als: Ok.self)
        }
        return true
    }
}
