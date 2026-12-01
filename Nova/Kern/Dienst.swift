// Verbindung zum Nova-Server: dieselben Schnittstellen wie die Web-Seite, aber direkt aus der App.
// Mit „-Demo“ gestartet (nur im Simulator für Bilder) liefert der Dienst Beispieldaten statt echter Daten.
import Foundation

// MARK: Daten vom Server

struct StartDaten: Codable {
    var wichtig: [Wichtig] = []
    var wetter: Wetter?
    var termine: [Termin]?
    var alle_termine: [Termin]?
    var erinnerungen: [Erinnerung]?
    var app_neu: AppNeu?
}
struct Wichtig: Codable, Hashable { var art: String; var titel: String; var text: String }
struct Wetter: Codable, Hashable {
    var ort: String; var jetzt: Int; var lage: String; var max: Int; var min: Int; var regen: Int
    var tag: String?; var morgen: String?; var sonnenuntergang: String?
}
struct Termin: Codable, Identifiable, Hashable {
    var id: String; var titel: String; var beginn: String; var ende: String
    var ganztags: Bool?; var ort: String?; var kalender: String?
    var start: Date { Zeit.lies(beginn) ?? .distantPast }
    var schluss: Date { Zeit.lies(ende) ?? start.addingTimeInterval(3600) }
    var istGanztags: Bool { ganztags ?? false }
}
struct Erinnerung: Codable, Identifiable, Hashable {
    var id: String; var titel: String; var faellig: String?; var liste: String?
    var datum: Date? { faellig.flatMap(Zeit.lies) }
    var ueberfaellig: Bool { (datum ?? .distantFuture) < Zeit.jetzt() }
}
struct AppNeu: Codable, Hashable { var build: Int; var hat: Int; var link: String }

struct Projekt: Codable, Identifiable, Hashable {
    var id: String; var name: String; var beschreibung: String?; var zuletzt: String?; var letzte: String?
}
struct ProjektDetail: Codable {
    var projekt: Projekt; var verlauf: [Eintrag]; var routinen: [Routine]; var notizen: String
}
struct Rueckfrage: Codable, Hashable { var text: String; var optionen: [String] }
struct Eintrag: Codable, Hashable, Identifiable {
    var zeit: String; var wer: String; var text: String
    var frage: Rueckfrage?
    var id: String { zeit + wer + String(text.prefix(40)) }
    init(zeit: String, wer: String, text: String, frage: Rueckfrage? = nil) { self.zeit = zeit; self.wer = wer; self.text = text; self.frage = frage }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        zeit = (try? c.decode(String.self, forKey: .zeit)) ?? ""
        wer = (try? c.decode(String.self, forKey: .wer)) ?? ""
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        frage = try? c.decode(Rueckfrage.self, forKey: .frage)
    }
}
/// Nachsichtig gelesen: ein unerwartetes Feld vom Server darf nie das ganze Projekt blockieren.
struct Routine: Codable, Identifiable, Hashable {
    var id: String; var name: String; var text: String?; var aktiv: Bool?; var wolke: String?
    var wann: String?; var laeuft: Bool?; var naechster: String?; var gesperrt: Bool?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "Routine"
        text = try? c.decode(String.self, forKey: .text)
        aktiv = try? c.decode(Bool.self, forKey: .aktiv)
        wolke = try? c.decode(String.self, forKey: .wolke)
        wann = try? c.decode(String.self, forKey: .wann)
        laeuft = try? c.decode(Bool.self, forKey: .laeuft)
        naechster = try? c.decode(String.self, forKey: .naechster)
        gesperrt = (try? c.decode(Bool.self, forKey: .gesperrt)) ?? ((try? c.decode(String.self, forKey: .gesperrt)).map { !$0.isEmpty })
    }
}
/// Ein Auftrag an Nova (läuft, wartet auf Basti, erledigt, fehler) – für die Aktivitäten-Seite.
struct Auftrag: Codable, Identifiable, Hashable {
    var id: String; var pid: String; var name: String; var auftrag: String
    var quelle: String?; var status: String; var stand: String?; var beginn: String; var ende: String?
    var ergebnis: String?; var frage: Rueckfrage?
}
struct AuftragListe: Codable { var auftraege: [Auftrag] }
struct WolkeStand: Codable, Hashable { var enabled: Bool?; var next_run_at: String?; var last_fired_at: String?; var status: String? }
struct Einstellungen: Codable {
    var ort: String?; var region: String?; var geraete: [String]?; var dienste: [DienstStand]?; var fassung: String?
    var anruf_bei_fragen: Bool?
}
struct DienstStand: Codable, Hashable, Identifiable { var name: String; var laeuft: Bool; var id: String { name } }

enum StromTeil { case teil(String), status(String), fertig }

enum DienstFehler: LocalizedError {
    case keineAdresse, status(Int, String?)
    var errorDescription: String? {
        switch self {
        case .keineAdresse: return "In dieser App-Fassung fehlt die Adresse von Nova."
        case .status(403, _): return "Dieses Gerät ist für Nova nicht freigegeben."
        case .status(_, let t?): return t
        case .status(let c, nil): return "Nova antwortet nicht (\(c))."
        }
    }
}

// MARK: Zeit

enum Zeit {
    static let demo = ProcessInfo.processInfo.arguments.contains("-Demo")
    /// Im Beispielmodus ist es immer heute 9:41 – passend zur Statusleiste der Bilder.
    static func jetzt() -> Date {
        guard demo else { return Date() }
        return Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
    }
    private static let a = ISO8601DateFormatter()
    private static let b: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let lokal: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; return f }()
    private static let lokalKurz: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; return f }()
    static func lies(_ s: String) -> Date? { a.date(from: s) ?? b.date(from: s) ?? lokal.date(from: s) ?? lokalKurz.date(from: s) }
    static func iso(_ d: Date) -> String { a.string(from: d) }
    private static let uhrFormat: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"; return f }()
    private static let relativFormat: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateTimeStyle = .named; return f }()
    private static let tagKurz: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEE HH:mm"; return f }()
    private static let tagLang: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE, d. MMMM, HH:mm"; return f }()
    /// „Di. 08:06“ bzw. „Dienstag, 1. Dezember, 08:06“.
    static func tagUhr(_ d: Date, lang: Bool = false) -> String { (lang ? tagLang : tagKurz).string(from: d) }
    /// Immer 24-Stunden-Uhr, z. B. 13:00.
    static func uhr(_ d: Date) -> String { uhrFormat.string(from: d) }
    /// „vor 2 Stunden“, „gestern“ – gemessen an Novas Jetzt (im Beispielmodus 9:41).
    static func relativ(_ d: Date) -> String { relativFormat.localizedString(for: d, relativeTo: jetzt()) }
}

// MARK: Dienst

final class Dienst: @unchecked Sendable {
    static let shared = Dienst()
    private let sitzung: URLSession = {
        let k = URLSessionConfiguration.default
        k.timeoutIntervalForRequest = 20
        k.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: k)
    }()

    var basis: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "NovaURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    private func anfrage(_ pfad: String, daten: [String: Any]? = nil, frist: TimeInterval = 20) throws -> URLRequest {
        guard let b = basis, let u = URL(string: pfad, relativeTo: b) else { throw DienstFehler.keineAdresse }
        var r = URLRequest(url: u, timeoutInterval: frist)
        if let daten {
            r.httpMethod = "POST"
            r.setValue("1", forHTTPHeaderField: "X-Nova")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        }
        return r
    }

    private func pruefe(_ antwort: URLResponse, _ roh: Data?) throws {
        guard let h = antwort as? HTTPURLResponse else { throw DienstFehler.status(0, nil) }
        guard (200..<300).contains(h.statusCode) else {
            let t = roh.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["fehler"] as? String
            throw DienstFehler.status(h.statusCode, t)
        }
    }

    /// GET und als Typ lesen. Im Beispielmodus kommen Beispieldaten.
    func hole<T: Decodable>(_ pfad: String, als: T.Type) async throws -> T {
        if Zeit.demo, let d = Beispiel.antwort(pfad) { return try JSONDecoder().decode(T.self, from: d) }
        let (roh, antwort) = try await sitzung.data(for: anfrage(pfad))
        try pruefe(antwort, roh)
        return try JSONDecoder().decode(T.self, from: roh)
    }

    /// POST mit Antwort.
    func schicke<T: Decodable>(_ pfad: String, _ daten: [String: Any], als: T.Type, frist: TimeInterval = 20) async throws -> T {
        let (roh, antwort) = try await sitzung.data(for: anfrage(pfad, daten: daten, frist: frist))
        try pruefe(antwort, roh)
        return try JSONDecoder().decode(T.self, from: roh)
    }

    /// Datei roh hochladen (für Nova: Datei aus iCloud Drive). Großzügige Frist.
    func ladeHoch(_ pfad: String, _ inhalt: Data) async throws {
        guard let b = basis, let u = URL(string: pfad, relativeTo: b) else { throw DienstFehler.keineAdresse }
        var r = URLRequest(url: u, timeoutInterval: 120)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "X-Nova")
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (roh, antwort) = try await sitzung.upload(for: r, from: inhalt)
        try pruefe(antwort, roh)
    }

    /// Datei roh holen (für Nova: Datei, die in iCloud Drive abgelegt werden soll).
    func holeRoh(_ pfad: String) async throws -> Data {
        let r = try anfrage(pfad, frist: 120)
        let (roh, antwort) = try await sitzung.data(for: r)
        try pruefe(antwort, roh)
        return roh
    }

    /// POST ohne Antwort (Fehler werden still verworfen, z. B. Gerätedaten).
    func sende(_ pfad: String, _ daten: [String: Any]) async {
        guard !Zeit.demo, let r = try? anfrage(pfad, daten: daten) else { return }
        _ = try? await sitzung.data(for: r)
    }

    /// POST mit gestreamter Antwort (Server-Sent Events: teil, status, fertig, fehler).
    func strom(_ pfad: String, _ daten: [String: Any]) -> AsyncThrowingStream<StromTeil, Error> {
        AsyncThrowingStream { fort in
            let arbeit = Task {
                do {
                    if Zeit.demo {
                        for w in Beispiel.antwortText.split(separator: " ") { try await Task.sleep(nanoseconds: 40_000_000); fort.yield(.teil(w + " ")) }
                        fort.yield(.fertig); fort.finish(); return
                    }
                    let (bytes, antwort) = try await sitzung.bytes(for: anfrage(pfad, daten: daten, frist: 300))
                    try pruefe(antwort, nil)
                    for try await zeile in bytes.lines where zeile.hasPrefix("data: ") {
                        guard let d = try? JSONSerialization.jsonObject(with: Data(zeile.dropFirst(6).utf8)) as? [String: Any] else { continue }
                        if let t = d["teil"] as? String { fort.yield(.teil(t)) }
                        if let s = d["status"] as? String { fort.yield(.status(s)) }
                        if d["fehler"] != nil { throw DienstFehler.status(500, "Das hat gerade nicht geklappt. Versuch es gleich noch einmal.") }
                        if d["fertig"] != nil { fort.yield(.fertig) }
                    }
                    fort.finish()
                } catch { fort.finish(throwing: error) }
            }
            fort.onTermination = { _ in arbeit.cancel() }
        }
    }
}

// MARK: Ablage (letzter Stand für den Sofortstart)

enum Ablage {
    private static var ordner: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Nova", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func lies<T: Decodable>(_ name: String, als: T.Type) -> T? {
        guard !Zeit.demo, let d = try? Data(contentsOf: ordner.appendingPathComponent(name + ".json")) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    static func schreib<T: Encodable>(_ name: String, _ wert: T) {
        guard !Zeit.demo, let d = try? JSONEncoder().encode(wert) else { return }
        try? d.write(to: ordner.appendingPathComponent(name + ".json"), options: [.atomic, .completeFileProtection])
    }
}
