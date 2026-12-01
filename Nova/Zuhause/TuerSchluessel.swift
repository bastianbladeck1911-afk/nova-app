// Haustür öffnen nur mit Face ID: ein Schlüssel im Sicherheitschip (Secure Enclave), der das iPhone nie verlässt.
// Jede Öffnung wird damit unterschrieben; der Tresor auf dem Nova-Server prüft die Unterschrift.
import Foundation
import LocalAuthentication
import Security

enum TuerSchluessel {
    private static let marke = Data("de.basti.nova.tuer".utf8)

    static var vorhanden: Bool { schluessel() != nil }

    private static func schluessel() -> SecKey? {
        let q: [String: Any] = [kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: marke,
                                kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom, kSecReturnRef as String: true]
        var ref: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess, let r = ref else { return nil }
        return (r as! SecKey)
    }

    /// Erzeugt den Schlüssel (falls noch keiner da ist) und gibt den öffentlichen Teil zurück (Base64, X9.63).
    static func oeffentlich() throws -> String {
        let k: SecKey
        if let vorhanden = schluessel() { k = vorhanden } else {
            var fehler: Unmanaged<CFError>?
            guard let zugang = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                                [.privateKeyUsage, .biometryCurrentSet], &fehler) else { throw fehler!.takeRetainedValue() as Error }
            let attr: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits as String: 256,
                                       kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
                                       kSecPrivateKeyAttrs as String: [kSecAttrIsPermanent as String: true, kSecAttrApplicationTag as String: marke,
                                                                       kSecAttrAccessControl as String: zugang]]
            guard let neu = SecKeyCreateRandomKey(attr as CFDictionary, &fehler) else { throw fehler!.takeRetainedValue() as Error }
            k = neu
        }
        var fehler: Unmanaged<CFError>?
        guard let pub = SecKeyCopyPublicKey(k), let roh = SecKeyCopyExternalRepresentation(pub, &fehler) as Data? else {
            throw NSError(domain: "Nova", code: 1, userInfo: [NSLocalizedDescriptionKey: "Schlüssel nicht lesbar"])
        }
        return roh.base64EncodedString()
    }

    /// Unterschreibt „tuer|<Türöffner>|<Zeit>“ – iOS verlangt dafür Face ID.
    static func unterschreibe(_ oeffner: String, zeit: Int) async throws -> String {
        try await Task.detached {
            guard let k = schluessel() else { throw NSError(domain: "Nova", code: 2, userInfo: [NSLocalizedDescriptionKey: "Noch kein Tür-Schlüssel eingerichtet."]) }
            var fehler: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(k, .ecdsaSignatureMessageX962SHA256, Data("tuer|\(oeffner)|\(zeit)".utf8) as CFData, &fehler) as Data? else {
                throw NSError(domain: "Nova", code: 3, userInfo: [NSLocalizedDescriptionKey: "Face ID abgebrochen."])
            }
            return sig.base64EncodedString()
        }.value
    }

    static func loesche() {
        SecItemDelete([kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: marke] as CFDictionary)
    }
}
