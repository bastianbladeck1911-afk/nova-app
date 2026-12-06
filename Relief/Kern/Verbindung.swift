import CryptoKit
import Foundation

/// Verbindung zum Butler-Kern auf dem Nova-Server. Die Adresse steht nie im Code: sie kommt beim Bauen in die Info.plist.
enum Verbindung {
    static let basis: URL? = {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "NovaURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }()

    static var eingerichtet: Bool { basis != nil }

    enum Fehler: LocalizedError {
        case keineAdresse
        case antwort(Int, String?)
        var errorDescription: String? {
            switch self {
            case .keineAdresse: return "Nova ist in dieser Fassung nicht eingerichtet."
            case .antwort(_, let text?): return text
            case .antwort(let status, nil): return "Nova antwortet gerade nicht (\(status))."
            }
        }
    }

    private struct Meldung: Decodable { var fehler: String? }

    static func anfrage(_ pfad: String, daten: [String: Any]? = nil, frist: TimeInterval = 15) throws -> URLRequest {
        guard let basis, let ziel = URL(string: "/kern/" + pfad, relativeTo: basis) else { throw Fehler.keineAdresse }
        var r = URLRequest(url: ziel, timeoutInterval: frist)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if let daten {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("1", forHTTPHeaderField: "X-Nova")       // Schreibzugriffe nimmt der Kern nur von der App an
            r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        }
        return r
    }

    static func hole<T: Decodable>(_ pfad: String, als: T.Type, frist: TimeInterval = 15) async throws -> T {
        try await lies(anfrage(pfad, frist: frist), als: T.self)
    }

    static func schicke<T: Decodable>(_ pfad: String, _ daten: [String: Any], als: T.Type, frist: TimeInterval = 15) async throws -> T {
        try await lies(anfrage(pfad, daten: daten, frist: frist), als: T.self)
    }

    /// Übersichtsdienst des Nova-Servers (liegt neben dem Kern unter demselben Namen).
    static func uebersicht<T: Decodable>(_ datei: String, als: T.Type) async throws -> T {
        guard let basis, let ziel = URL(string: "/uebersicht/" + datei, relativeTo: basis) else { throw Fehler.keineAdresse }
        var r = URLRequest(url: ziel, timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        return try await lies(r, als: T.self)
    }

    /// Startet etwas am Übersichtsdienst (bisher nur die Website-Prüfung); der Dienst nimmt dort keinen Inhalt entgegen.
    static func uebersichtStarten<T: Decodable>(_ datei: String, als: T.Type) async throws -> T {
        guard let basis, let ziel = URL(string: "/uebersicht/" + datei, relativeTo: basis) else { throw Fehler.keineAdresse }
        var r = URLRequest(url: ziel, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.cachePolicy = .reloadIgnoringLocalCacheData
        return try await lies(r, als: T.self)
    }

    /// Schickt eine kleine Angabe an den Übersichtsdienst (Auftrag zur Website-Prüfung anlegen oder zurückziehen).
    static func uebersichtSenden<T: Decodable>(_ datei: String, _ daten: [String: String], als: T.Type) async throws -> T {
        guard let basis, let ziel = URL(string: "/uebersicht/" + datei, relativeTo: basis) else { throw Fehler.keineAdresse }
        var r = URLRequest(url: ziel, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        return try await lies(r, als: T.self)
    }

    private static func lies<T: Decodable>(_ r: URLRequest, als: T.Type) async throws -> T {
        let (roh, antwort) = try await URLSession.shared.data(for: r)
        let status = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Fehler.antwort(status, (try? JSONDecoder().decode(Meldung.self, from: roh))?.fehler)
        }
        return try JSONDecoder().decode(T.self, from: roh)
    }

    /// Antwort auf eine Frage, Stück für Stück.
    static func frage(_ text: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { strom in
            let aufgabe = Task {
                do {
                    let (zeilen, antwort) = try await URLSession.shared.bytes(for: anfrage("frage", daten: ["text": text], frist: 180))
                    let status = (antwort as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else { throw Fehler.antwort(status, status == 409 ? "Ich beantworte gerade noch eine andere Frage." : nil) }
                    for try await zeile in zeilen.lines {
                        guard zeile.hasPrefix("data: "), let d = zeile.dropFirst(6).data(using: .utf8),
                              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                        if let teil = o["teil"] as? String { strom.yield(teil) }
                        if let f = o["fehler"] as? String { throw Fehler.antwort(502, f) }
                    }
                    strom.finish()
                } catch {
                    strom.finish(throwing: error)
                }
            }
            strom.onTermination = { _ in aufgabe.cancel() }
        }
    }
}

// MARK: Was der Kern liefert (nachsichtig gelesen: ein unerwartetes Feld darf nie alles blockieren)

struct KernStand: Decodable {
    var haus: KernHaus
    var haus_fehler: String?
    var auftraege: [KernAuftrag]
    /// Gesetzt, wenn die Aufträge nicht lesbar waren: dann sagt die leere Liste nichts aus
    var auftraege_fehler: String?
    var marke: String
}

struct KernHaus: Decodable {
    var raeume: [KernRaum]
    var szenen: [KernSzene]
    var letzte_szene: String?
}

struct KernRaum: Decodable {
    var name: String
    var temperatur: Double?
    var geraete: [KernGeraet]
    enum K: String, CodingKey { case name, temperatur, geraete }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        temperatur = (try? c.decode(Double.self, forKey: .temperatur)) ?? (try? c.decode(String.self, forKey: .temperatur)).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        geraete = (try? c.decode([KernGeraet].self, forKey: .geraete)) ?? []
    }
}

struct KernLicht: Decodable {
    var farbe: Bool?
    var weiss: Bool?
    var hs: [Double]?
    var kelvin: Int?
}

struct KernGeraet: Decodable {
    var id: String
    var art: String
    var name: String
    var an: Bool
    var erreichbar: Bool
    var helligkeit: Int
    var zustand: String?
    var klasse: String?
    var licht: KernLicht?
    var schaltbar: Bool
    enum K: String, CodingKey { case id, art, name, an, erreichbar, helligkeit, zustand, klasse, licht, schaltbar }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        art = (try? c.decode(String.self, forKey: .art)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        an = (try? c.decode(Bool.self, forKey: .an)) ?? false
        erreichbar = (try? c.decode(Bool.self, forKey: .erreichbar)) ?? true
        helligkeit = (try? c.decode(Int.self, forKey: .helligkeit)) ?? 0
        zustand = try? c.decode(String.self, forKey: .zustand)
        klasse = try? c.decode(String.self, forKey: .klasse)
        licht = try? c.decode(KernLicht.self, forKey: .licht)
        schaltbar = (try? c.decode(Bool.self, forKey: .schaltbar)) ?? false
    }
}

struct KernSzene: Decodable {
    var id: String
    var name: String?
    var raum: String?
}

struct KernFrage: Decodable, Equatable {
    var text: String
    var optionen: [String]
    enum K: String, CodingKey { case text, optionen }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        optionen = (try? c.decode([String].self, forKey: .optionen)) ?? []
    }
}

struct KernAuftrag: Decodable {
    var id: String
    var pid: String?
    var projekt: String?
    var titel: String?
    var status: String
    var stand: String?
    var ergebnis: String?
    var frage: KernFrage?
    var frage_id: String?
    var prozent: Int
    var rest_sekunden: Int?
}

struct KernAntwort: Decodable {
    var art: String
    var kurz: String?
    var titel: String?
    var wann: String?
    var bis: String?
    var unsicher: Bool?
    var geschaltet: Int?
}

struct KernOk: Decodable {
    var ok: Bool?
    var ms: Int?
}

/// Eindeutige Kennung einer Rückfrage – genauso gebildet wie im Kern (`fragen_id`), auch aus dem Text einer Mitteilung.
enum FragenID {
    static func bilde(aid: String, text: String) -> String {
        let gekuerzt = String(String.UnicodeScalarView(text.unicodeScalars.prefix(300)))
        return SHA256.hash(data: Data((aid + "|" + gekuerzt).utf8)).map { String(format: "%02x", $0) }.joined().prefix(16).description
    }
    /// Prüfwert, der auch im Test des Kerns steht: rechnen beide Seiten gleich?
    static var stimmt: Bool { bilde(aid: "0123456789", text: "Darf ich buchen?") == "66f1b44bf80ed180" }
}
