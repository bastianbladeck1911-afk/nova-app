import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// JSON-Wert für die Signatur. Nur Text, ganze Zahlen, Wahrheitswerte, null, Listen, Objekte (wie der Hub).
enum JWert: Decodable, Equatable {
    case text(String), zahl(Int), wahr(Bool), nichts, liste([JWert]), objekt([String: JWert])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nichts }
        else if let b = try? c.decode(Bool.self) { self = .wahr(b) }
        else if let i = try? c.decode(Int.self) { self = .zahl(i) }
        else if let t = try? c.decode(String.self) { self = .text(t) }
        else if let l = try? c.decode([JWert].self) { self = .liste(l) }
        else { self = .objekt(try c.decode([String: JWert].self)) }
    }

    /// RFC 8785 (kanonisches JSON) – dieselben Bytes wie `kanonisch()` im Hub.
    var kanonisch: String {
        switch self {
        case .nichts: return "null"
        case .wahr(let b): return b ? "true" : "false"
        case .zahl(let i): return String(i)
        case .text(let t): return JWert.zitat(t)
        case .liste(let l): return "[" + l.map(\.kanonisch).joined(separator: ",") + "]"
        case .objekt(let o):
            let sortiert = o.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            return "{" + sortiert.map { JWert.zitat($0) + ":" + o[$0]!.kanonisch }.joined(separator: ",") + "}"
        }
    }

    static func zitat(_ t: String) -> String {
        var r = "\""
        for u in t.unicodeScalars {
            switch u {
            case "\"": r += "\\\""
            case "\\": r += "\\\\"
            case "\u{08}": r += "\\b"
            case "\u{0C}": r += "\\f"
            case "\n": r += "\\n"
            case "\r": r += "\\r"
            case "\t": r += "\\t"
            default:
                if u.value < 0x20 { r += String(format: "\\u%04x", u.value) } else { r.unicodeScalars.append(u) }
            }
        }
        return r + "\""
    }
}

/// Schlüssel im Secure Enclave des Geräts. Verlässt das Gerät nie; jede Unterschrift braucht Face ID.
/// `probe`: alter Schlüsseltest. `nova`: der echte Schlüssel für Nova OS (eigener Eintrag).
struct Schluessel {
    let konto: String
    static let probe = Schluessel(konto: "nova-os-schluessel-probe")
    static let nova = Schluessel(konto: "nova-os-schluessel")

    static var verfuegbar: Bool { SecureEnclave.isAvailable }

    var vorhanden: Bool { (try? laden()) != nil }

    func anlegen() throws -> P256.Signing.PublicKey {
        var fehler: Unmanaged<CFError>?
        guard let zugriff = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                            [.privateKeyUsage, .biometryCurrentSet], &fehler) else {
            throw fehler!.takeRetainedValue() as Error
        }
        let schluessel = try SecureEnclave.P256.Signing.PrivateKey(accessControl: zugriff)
        loeschen()
        let eintrag: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: konto,
                                      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                      kSecValueData as String: schluessel.dataRepresentation]
        let status = SecItemAdd(eintrag as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return schluessel.publicKey
    }

    func loeschen() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: konto] as CFDictionary)
    }

    private func laden(_ kontext: LAContext? = nil) throws -> SecureEnclave.P256.Signing.PrivateKey? {
        var ergebnis: CFTypeRef?
        let frage: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: konto,
                                    kSecReturnData as String: true]
        guard SecItemCopyMatching(frage as CFDictionary, &ergebnis) == errSecSuccess, let daten = ergebnis as? Data else { return nil }
        return try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: daten, authenticationContext: kontext)
    }

    var oeffentlich: P256.Signing.PublicKey? { try? laden()?.publicKey }

    /// Unterschreibt genau diese Bytes (Face ID erscheint). Rückgabe: DER, Base64 mit Padding.
    func unterschreiben(_ daten: Data, grund: String) throws -> String {
        let kontext = LAContext()
        kontext.localizedReason = grund
        guard let schluessel = try laden(kontext) else { throw CocoaError(.keyValueValidation) }
        return try schluessel.signature(for: daten).derRepresentation.base64EncodedString()
    }
}

/// Antworten der Schlüsselprobe auf dem Nova-Server.
struct ProbeStand: Decodable { let hub: String; let fenster_offen: Bool; let geraete: [String] }
struct ProbeAnfrage: Decodable { let hub: String; let zweck: String; let einmalwert: String; let inhalt: JWert }
struct ProbeAntwort: Decodable { let ok: Bool; let meldung: String?; let fehler: String? }

enum Schluesselprobe {
    static func adresse(_ pfad: String) throws -> URL {
        guard let basis = Verbindung.basis, let u = URL(string: "/schluesselprobe/" + pfad, relativeTo: basis) else {
            throw URLError(.badURL)
        }
        return u
    }

    static func senden<T: Decodable>(_ pfad: String, _ koerper: Data?, als: T.Type) async throws -> T {
        var r = URLRequest(url: try adresse(pfad), timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if let koerper {
            r.httpMethod = "POST"; r.httpBody = koerper
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (roh, _) = try await URLSession.shared.data(for: r)
        return try JSONDecoder().decode(T.self, from: roh)
    }

    static func stand() async throws -> ProbeStand { try await senden("stand", nil, als: ProbeStand.self) }

    static func anmelden(geraet: String, _ oeff: P256.Signing.PublicKey) async throws -> ProbeAntwort {
        let k = try JSONSerialization.data(withJSONObject: ["geraet": geraet, "oeffentlich": oeff.derRepresentation.base64EncodedString()])
        return try await senden("anmelden", k, als: ProbeAntwort.self)
    }

    /// Holt eine Anfrage vom Hub, unterschreibt mit Face ID und lässt den Hub prüfen.
    /// `verfaelschen`: ändert den Inhalt nach dem Unterschreiben – der Hub muss dann ablehnen.
    static func probe(geraet: String, verfaelschen: Bool) async throws -> ProbeAntwort {
        let a = try await senden("anfrage", Data("{}".utf8), als: ProbeAnfrage.self)
        let bytes = Data(JWert.objekt(["zweck": .text(a.zweck), "hub": .text(a.hub),
                                       "einmalwert": .text(a.einmalwert), "inhalt": a.inhalt]).kanonisch.utf8)
        let sig = try Schluessel.probe.unterschreiben(bytes, grund: "Nova-Schlüsseltest unterschreiben")
        var inhalt = a.inhalt
        if verfaelschen, case .objekt(var o) = inhalt { o["text"] = .text("Verfälscht"); inhalt = .objekt(o) }
        let umschlag = "{\"umschlag\":{\"schluessel_id\":" + JWert.zitat(geraet) + ",\"zweck\":" + JWert.zitat(a.zweck)
            + ",\"hub\":" + JWert.zitat(a.hub) + ",\"einmalwert\":" + JWert.zitat(a.einmalwert)
            + ",\"inhalt\":" + inhalt.kanonisch + ",\"signatur\":" + JWert.zitat(sig) + "}}"
        return try await senden("pruefen", Data(umschlag.utf8), als: ProbeAntwort.self)
    }
}
