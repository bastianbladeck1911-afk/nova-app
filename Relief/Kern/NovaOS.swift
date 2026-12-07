import CryptoKit
import Foundation

/// Verbindung zu Nova OS (Hub und Not-Aus) über Tailscale: /nova-hub/… und /nova-notaus/….
/// Alles Wichtige wird mit dem Schlüssel im Secure Enclave unterschrieben (Face ID).
/// Signiert werden die RFC-8785-Bytes von {zweck, hub, einmalwert, inhalt} – genau wie im Hub.
enum NovaOS {
    struct Fehler: LocalizedError { let text: String; var errorDescription: String? { text } }

    // MARK: Antworten
    struct Geraet: Decodable, Identifiable { let name: String; let fingerabdruck: String; let zwecke: [String]; let gesperrt: Bool; var id: String { name } }
    struct Antrag: Decodable, Identifiable { let id: String; let geraet: String; let von: String; let fingerabdruck: String; let in_sekunden: Int }
    struct Stand: Decodable { let hub: String; let geraete: [Geraet]; let ausstehend: [Antrag] }
    struct Anfrage: Decodable, Identifiable { let id: String; let akteur: String; let faehigkeit: String; let text: String; let noch_sekunden: Int }
    struct Anfragen: Decodable { let anfragen: [Anfrage]; let notaus: Bool }
    struct Vorlage: Decodable { let zweck: String; let hub: String; let einmalwert: String; let inhalt: JWert; let text: String? }
    struct Kandidat: Decodable { let geraet: String?; let oeffentlich: String?; let fingerabdruck: String?; let absender: String? }
    struct NotausStand: Decodable { let aktiv: Bool; let stand: Int; let von: String?; let grund: String? }
    struct NotausVorlage: Decodable { let hub: String?; let einmalwert: String; let stand: Int }
    struct Zugang: Decodable, Identifiable { let name: String; let seit: Int; var id: String { name } }
    struct Tresor: Decodable { let zugaenge: [Zugang] }
    struct Leer: Decodable {}
    struct FehlerAntwort: Decodable { let fehler: String }
    struct NotausErgebnis: Decodable { let wirkfehler: [String]? }
    struct Ergebnis: Decodable { let ergebnis: String?; let status: String?; let fingerabdruck: String?; let hinweis: String? }

    /// Zugänge, die die Einrichtung verlangt (wie ZUGAENGE_PFLICHT in einrichtung.py).
    static let pflicht = ["ha-token", "github-token"]
    static let zwecke = ["okay", "rechte", "schluessel"]

    /// Name dieses Geräts im Schlüsselbund.
    /// Aus der Modellkennung (z. B. „iPad16,3“), ohne UIKit – so geht es auch außerhalb des Hauptfadens.
    static let geraet: String = {
        var u = utsname(); uname(&u)
        let modell = withUnsafeBytes(of: &u.machine) { roh in String(decoding: roh.prefix { b in b != 0 }, as: UTF8.self) }
        return modell.hasPrefix("iPad") ? "ipad" : "iphone"
    }()
    static let schluessel = Schluessel.nova

    // MARK: Netz
    static func senden<T: Decodable>(_ dienst: String, _ pfad: String, _ koerper: String? = nil, als: T.Type) async throws -> T {
        guard let basis = Verbindung.basis, let u = URL(string: "/\(dienst)/\(pfad)", relativeTo: basis) else {
            throw Fehler(text: "Keine Adresse zum Nova-Server")
        }
        var r = URLRequest(url: u, timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if let koerper {
            r.httpMethod = "POST"; r.httpBody = Data(koerper.utf8)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (roh, antwort) = try await URLSession.shared.data(for: r)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw Fehler(text: (try? JSONDecoder().decode(FehlerAntwort.self, from: roh).fehler) ?? "Nova antwortet nicht (\(code))")
        }
        return try JSONDecoder().decode(T.self, from: roh)
    }

    static func hub<T: Decodable>(_ pfad: String, _ koerper: String? = nil, als: T.Type) async throws -> T {
        try await senden("nova-hub", pfad, koerper, als: als)
    }

    static func notaus<T: Decodable>(_ pfad: String, _ koerper: String? = nil, als: T.Type) async throws -> T {
        try await senden("nova-notaus", pfad, koerper, als: als)
    }

    /// Hub-Kennung, die beim ersten Verbinden gemerkt wurde. Nur für diesen Hub wird unterschrieben.
    static var festerHub: String? {
        get { UserDefaults.standard.string(forKey: "nova-os-hub") }
        set { UserDefaults.standard.set(newValue, forKey: "nova-os-hub") }
    }

    /// Entfernt Steuer-, Zeilen- und Richtungszeichen aus Texten, die angezeigt werden (gegen Täuschung).
    static func sauber(_ t: String) -> String {
        String(String.UnicodeScalarView(t.unicodeScalars.filter { u in
            !(u.properties.generalCategory == .control || u.properties.generalCategory == .format
              || u.properties.generalCategory == .lineSeparator || u.properties.generalCategory == .paragraphSeparator)
        }))
    }

    // MARK: Unterschrift
    /// Unterschreibt mit Face ID und gibt den fertigen Umschlag zurück.
    /// `hubPruefen: false` nur für das Auslösen des Not-Aus (stoppt nur, schadet also nie).
    static func umschlag(zweck: String, hub: String, einmalwert: String, inhalt: JWert, grund: String, hubPruefen: Bool = true) throws -> JWert {
        guard !hubPruefen || hub == festerHub else { throw Fehler(text: "Unbekannte Hub-Kennung – nichts unterschrieben") }
        let bytes = Data(JWert.objekt(["zweck": .text(zweck), "hub": .text(hub), "einmalwert": .text(einmalwert), "inhalt": inhalt]).kanonisch.utf8)
        let sig = try schluessel.unterschreiben(bytes, grund: grund)
        return .objekt(["schluessel_id": .text(geraet), "zweck": .text(zweck), "hub": .text(hub),
                        "einmalwert": .text(einmalwert), "inhalt": inhalt, "signatur": .text(sig)])
    }

    /// Kurzer Fingerabdruck wie im Hub: SHA-256 über den öffentlichen Schlüssel (SPKI-DER), erste 16 Zeichen.
    static func fingerabdruck(_ k: P256.Signing.PublicKey) -> String {
        let hex = SHA256.hash(data: k.derRepresentation).map { String(format: "%02X", $0) }.joined()
        return stride(from: 0, to: 16, by: 4).map { i in
            String(hex[hex.index(hex.startIndex, offsetBy: i)..<hex.index(hex.startIndex, offsetBy: i + 4)])
        }.joined(separator: " ")
    }

    // MARK: Geräte
    static func stand() async throws -> Stand { try await hub("stand", als: Stand.self) }

    /// Dieses Gerät anmelden (Anmeldefenster muss am Mini-PC offen sein). Gibt den Fingerabdruck zurück.
    static func anmelden() async throws -> String {
        if !schluessel.vorhanden { _ = try schluessel.anlegen() }
        guard let k = schluessel.oeffentlich else { throw Fehler(text: "Schlüssel nicht lesbar") }
        let koerper = JWert.objekt(["geraet": .text(geraet), "oeffentlich": .text(k.derRepresentation.base64EncodedString())]).kanonisch
        let s = try await stand()
        let e = try await hub("anmelden", koerper, als: Ergebnis.self)
        festerHub = s.hub
        _ = e
        return fingerabdruck(k)          // selbst gerechnet, nicht vom Server übernommen
    }

    static func kandidat() async throws -> Kandidat { try await hub("kandidat", als: Kandidat.self) }

    /// Ein neues Gerät (z. B. iPad) mit diesem Gerät bestätigen.
    static func bestaetigen(_ k: Kandidat) async throws -> String {
        guard let g = k.geraet, let o = k.oeffentlich else { throw Fehler(text: "Kein neues Gerät gefunden") }
        struct E: Decodable { let hub: String; let einmalwert: String }
        let e = try await hub("einmalwert", #"{"zweck":"schluessel"}"#, als: E.self)
        let z = JWert.liste(zwecke.map { .text($0) })
        let inhalt = JWert.objekt(["aktion": .text("hinzufuegen"), "geraet": .text(g), "oeffentlich": .text(o), "zwecke": z])
        let u = try umschlag(zweck: "schluessel", hub: e.hub, einmalwert: e.einmalwert, inhalt: inhalt, grund: "Neues Gerät „\(g)“ zu Nova hinzufügen")
        let koerper = JWert.objekt(["geraet": .text(g), "oeffentlich": .text(o), "zwecke": z, "umschlaege": .liste([u])]).kanonisch
        return try await hub("hinzufuegen", koerper, als: Ergebnis.self).ergebnis ?? ""
    }

    // MARK: Freigaben
    static func anfragen() async throws -> Anfragen { try await hub("anfragen", als: Anfragen.self) }

    static func okayVorlage(_ id: String) async throws -> Vorlage {
        let v = try await hub("okay-vorlage", JWert.objekt(["id": .text(id)]).kanonisch, als: Vorlage.self)
        guard case .objekt(let o) = v.inhalt, o["id"] == JWert.text(id), case .text(let f)? = o["faehigkeit"],
              v.zweck == "okay:" + f, Set(o.keys) == ["id", "akteur", "faehigkeit", "handlung"] else {
            throw Fehler(text: "Vorlage passt nicht zur Anfrage")
        }
        return v
    }

    /// Gibt den Status zurück: ausgefuehrt, gestoppt oder fehler.
    static func okay(_ id: String, _ v: Vorlage) async throws -> String {
        struct S: Decodable { let status: String }
        let u = try umschlag(zweck: v.zweck, hub: v.hub, einmalwert: v.einmalwert, inhalt: v.inhalt,
                             grund: sauber("Freigeben (\(v.zweck)): \(v.text ?? "")"))
        return try await hub("okay", JWert.objekt(["id": .text(id), "umschlag": u]).kanonisch, als: S.self).status
    }

    static func ablehnen(_ id: String) async throws {
        _ = try await hub("ablehnen", JWert.objekt(["id": .text(id)]).kanonisch, als: Leer.self)
    }

    // MARK: Not-Aus
    static func notausStand() async throws -> NotausStand { try await notaus("stand", als: NotausStand.self) }

    /// Gibt Wirkfehler zurück (leer = alles gestoppt). Ändert sich der Stand dazwischen, ein zweiter Versuch.
    static func notausAusloesen(versuch: Int = 1) async throws -> [String] {
        let v = try await notaus("vorlage", als: NotausVorlage.self)
        guard let hub = v.hub else { return try await notaus("ausloesen", "{}", als: NotausErgebnis.self).wirkfehler ?? [] }
        let inhalt = JWert.objekt(["aktion": .text("notaus"), "stand": .zahl(v.stand)])
        let u = try umschlag(zweck: "notaus", hub: hub, einmalwert: v.einmalwert, inhalt: inhalt, grund: "Not-Aus: alle KIs sofort stoppen", hubPruefen: false)
        do { return try await notaus("ausloesen", u.kanonisch, als: NotausErgebnis.self).wirkfehler ?? [] }
        catch let f as Fehler where versuch == 1 && f.text.contains("Stand") { return try await notausAusloesen(versuch: 2) }
    }

    /// Fingerabdruck dieses Geräts (nil ohne Schlüssel).
    static var eigenerFingerabdruck: String? { schluessel.oeffentlich.map { fingerabdruck($0) } }

    /// Fingerabdruck eines fremden Schlüssels, selbst gerechnet (nil, wenn unlesbar).
    static func fingerabdruck(base64 o: String) -> String? {
        guard let d = Data(base64Encoded: o), let k = try? P256.Signing.PublicKey(derRepresentation: d) else { return nil }
        return fingerabdruck(k)
    }

    static func notausAufheben() async throws {
        let v = try await notaus("einmalwert", "{}", als: NotausVorlage.self)
        guard let hub = v.hub else { throw Fehler(text: "Not-Aus kennt keinen Hub") }
        let inhalt = JWert.objekt(["aktion": .text("notaus-aufheben"), "stand": .zahl(v.stand)])
        let u = try umschlag(zweck: "notaus-aufheben", hub: hub, einmalwert: v.einmalwert, inhalt: inhalt, grund: "Not-Aus aufheben: KIs dürfen wieder arbeiten")
        _ = try await notaus("aufheben", u.kanonisch, als: Leer.self)
    }

    // MARK: Tresor
    static func nameOk(_ n: String) -> Bool { n.wholeMatch(of: #/[a-z0-9][a-z0-9._-]{0,63}/#) != nil }

    static func tresor() async throws -> [Zugang] { try await hub("tresor/liste", als: Tresor.self).zugaenge }

    /// aktion: eintragen, ersetzen oder loeschen. Der Wert geht nur an den Hub, unterschrieben wird seine Prüfsumme.
    static func tresorAendern(aktion: String, name: String, wert: String?) async throws -> String {
        guard nameOk(name) else { throw Fehler(text: "Name: nur a–z, 0–9, Punkt, Strich") }
        var anfrage: [String: JWert] = ["aktion": .text(aktion), "name": .text(name)]
        if let wert {
            guard !wert.isEmpty else { throw Fehler(text: "Wert ist leer") }
            anfrage["wert_sha256"] = .text(SHA256.hash(data: Data(wert.utf8)).map { String(format: "%02x", $0) }.joined())
        }
        let v = try await hub("tresor/vorlage", JWert.objekt(anfrage).kanonisch, als: Vorlage.self)
        let felder: Set<String> = wert == nil ? ["aktion", "name"] : ["aktion", "name", "wert_sha256"]
        guard case .objekt(let o) = v.inhalt, Set(o.keys) == felder, o["name"] == JWert.text(name),
              o["aktion"] == JWert.text("tresor-" + aktion), v.zweck == "okay:tresor-" + aktion,
              o["wert_sha256"] == anfrage["wert_sha256"] else { throw Fehler(text: "Vorlage passt nicht") }
        let grund = aktion == "loeschen" ? "Zugang „\(name)“ löschen" : "Zugang „\(name)“ in den Tresor legen"
        let u = try umschlag(zweck: v.zweck, hub: v.hub, einmalwert: v.einmalwert, inhalt: v.inhalt, grund: grund)
        var koerper: [String: JWert] = ["umschlag": u]
        if let wert { koerper["wert"] = .text(wert) }
        return try await hub("tresor", JWert.objekt(koerper).kanonisch, als: Ergebnis.self).ergebnis ?? ""
    }
}
