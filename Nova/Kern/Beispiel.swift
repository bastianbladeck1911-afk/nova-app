// Beispieldaten für die Bilder aus dem Simulator (Start mit „-Demo“). Keine echten Termine, Namen oder Orte von Basti.
import Foundation

enum Beispiel {
    static let antwortText = "Der Zahnarzt ist um 10:30 in Schwäbisch Gmünd. Fahr am besten gegen 10:05 los, dann bist du entspannt pünktlich."

    private static func um(_ h: Double, tag: Int = 0) -> String {
        let basis = Calendar.current.startOfDay(for: Date())
        return Zeit.iso(basis.addingTimeInterval(Double(tag) * 86400 + h * 3600))
    }

    private static func json(_ x: [String: Any]) -> Data? { try? JSONSerialization.data(withJSONObject: x) }

    static func antwort(_ pfad: String) -> Data? {
        switch pfad {
        case "/api/start":
            let termine: [[String: Any]] = [
                ["id": "t1", "titel": "Zahnarzt Dr. Weber", "beginn": um(10.5), "ende": um(11.5), "ganztags": false, "ort": "Schwäbisch Gmünd", "kalender": "Privat"],
                ["id": "t2", "titel": "Mittag mit Lena", "beginn": um(13), "ende": um(14), "ganztags": false, "ort": "Café am Markt", "kalender": "Privat"],
                ["id": "t3", "titel": "Einkaufen", "beginn": um(17), "ende": um(17.75), "ganztags": false, "ort": "", "kalender": "Familie"],
                ["id": "t4", "titel": "Bandprobe", "beginn": um(19.5), "ende": um(21.5), "ganztags": false, "ort": "Jugendhaus", "kalender": "Band"],
                ["id": "t5", "titel": "Geburtstag Oma", "beginn": um(0, tag: 3), "ende": um(24, tag: 3), "ganztags": true, "ort": "", "kalender": "Familie"],
            ]
            return json([
                "wichtig": [["art": "warn", "titel": "Sicherung mit Hinweis", "text": "Die Sicherung heute Nacht hat eine Abweichung gemeldet."]],
                "wetter": ["ort": "Heubach", "jetzt": 4, "lage": "bedeckt", "max": 6, "min": 1, "regen": 10, "tag": "bedeckt",
                           "morgen": "leichter Regen, 2 bis 7 °C, Regenrisiko 60 %", "sonnenuntergang": "16:31"] as [String: Any],
                "termine": Array(termine.prefix(3)), "alle_termine": termine,
                "erinnerungen": [
                    ["id": "e1", "titel": "Sauerteig füttern", "faellig": um(18, tag: -1), "liste": "Zuhause"],
                    ["id": "e2", "titel": "Blumen gießen", "faellig": um(9, tag: 3), "liste": "Zuhause"],
                    ["id": "e3", "titel": "Geschenk für Mama", "faellig": um(12, tag: 4), "liste": "Erledigen"],
                ] as [[String: Any]],
            ])
        case "/api/projekte":
            return json(["projekte": [
                ["id": "nova", "name": "Nova App", "beschreibung": "Die Nova-App selbst: Aussehen, Funktionen, Wünsche und Fehler.", "zuletzt": um(8.2), "letzte": "Die neue Startseite ist fertig."],
                ["id": "website", "name": "Website", "beschreibung": "Die Vereinswebsite: Inhalte, Termine, Prüfungen.", "zuletzt": um(7, tag: -1), "letzte": "Website-Check: alles in Ordnung."],
                ["id": "mini-pc", "name": "Mini-PC", "beschreibung": "Der Nova-Server zu Hause: Zustand, Dienste, Dateien.", "zuletzt": um(22, tag: -2), "letzte": "Speicher: 61 % frei."],
            ] as [[String: Any]]])
        case "/api/projekte/nova":
            return json([
                "projekt": ["id": "nova", "name": "Nova App", "beschreibung": "Die Nova-App selbst: Aussehen, Funktionen, Wünsche und Fehler."] as [String: Any],
                "verlauf": [
                    ["zeit": um(8.1), "wer": "du", "text": "Kannst du die Startseite ruhiger machen?"],
                    ["zeit": um(8.12), "wer": "nova", "text": "Klar. Ich zeige oben nur noch zwei Meldungen und schiebe Kalender und Erinnerungen auf „Dein Tag“."],
                    ["zeit": um(8.2), "wer": "du", "text": "Perfekt, und das Wetter bitte vom aktuellen Ort."],
                    ["zeit": um(8.21), "wer": "nova", "text": "Erledigt – das Wetter folgt jetzt deinem Standort, solange er höchstens drei Stunden alt ist."],
                ] as [[String: Any]],
                "routinen": [
                    ["id": "r1", "name": "Tagesdurchlauf", "text": "Prüft jeden Morgen Mails und Termine.", "aktiv": true, "wolke": "trig_beispiel1", "wann": "täglich 05:45"],
                    ["id": "r2", "name": "Website-Check", "text": "Schaut, ob alles erreichbar ist.", "aktiv": true, "wolke": "trig_beispiel2", "wann": "montags 07:00"],
                    ["id": "r3", "name": "Monatscheck", "text": "Großer Durchgang am Monatsanfang.", "aktiv": false, "wolke": "trig_beispiel3", "wann": "am 1. um 07:30"],
                ] as [[String: Any]],
                "notizen": "## Immer beachten\n- Nichts ohne Rückweg ändern\n\n## Offen\n- Widgets für den Home-Bildschirm\n- Spotify später",
            ])
        case "/api/einstellungen":
            return json(["ort": "Heubach", "region": "Baden-Württemberg", "geraete": ["iPhone", "iPad"],
                         "dienste": [["name": "Nova-Web", "laeuft": true], ["name": "Werkstatt", "laeuft": true], ["name": "Tresor", "laeuft": true]] as [[String: Any]],
                         "fassung": "01.12.2026, 07:30"])
        default:
            if pfad.hasSuffix("/wolke") {
                let stand: [String: Any] = ["enabled": true, "status": "SUCCEEDED", "last_fired_at": um(5.75), "next_run_at": um(5.75, tag: 1)]
                return json(["wolke": ["trig_beispiel1": stand]])
            }
            return nil
        }
    }
}
