// „Hey Siri, frag Nova“: Siri fragt nach der Frage, Nova antwortet, Siri liest die Antwort vor.
// Die Frage geht wie in der App an Nova-Web (gleiche Adresse, gleiche Geräte-Prüfung über Tailscale).
import AppIntents
import Foundation

struct FragNova: AppIntent {
    static var title: LocalizedStringResource = "Frag Nova"
    static var description = IntentDescription("Stellt Nova eine Frage und liest die Antwort vor.")
    static var openAppWhenRun = false
    // Gesperrtes iPhone: erst entsperren (Face ID), damit niemand Fremdes Nova über Siri ausfragen kann
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Frage", requestValueDialog: IntentDialog("Was möchtest du wissen?"))
    var frage: String

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let antwort = await NovaFrage.stelle(frage)
        return .result(value: antwort, dialog: "\(antwort)")
    }
}

struct NovaKurzbefehle: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FragNova(),
                    phrases: ["Frag \(.applicationName)", "\(.applicationName) fragen", "Frage an \(.applicationName)", "Sprich mit \(.applicationName)",
                              "\(.applicationName) Frage", "Ich habe eine Frage an \(.applicationName)", "Öffne \(.applicationName) Frage"],
                    shortTitle: "Frag Nova", systemImageName: "sparkles")
    }
}

enum NovaFrage {
    /// Schickt die Frage an Nova-Web und sammelt die gestreamte Antwort ein (höchstens 25 Sekunden, dann ein ehrlicher Hinweis).
    static func stelle(_ frage: String) async -> String {
        let text = frage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "Ich habe keine Frage verstanden." }
        guard let s = Bundle.main.object(forInfoDictionaryKey: "NovaURL") as? String, let basis = URL(string: s) else {
            return "In dieser App-Fassung fehlt die Adresse von Nova."
        }
        var anfrage = URLRequest(url: basis.appendingPathComponent("api/frag"), timeoutInterval: 25)
        anfrage.httpMethod = "POST"
        anfrage.setValue("1", forHTTPHeaderField: "X-Nova")
        anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
        anfrage.httpBody = try? JSONSerialization.data(withJSONObject: ["text": text])

        let arbeit = Task { () -> String in
            let (bytes, antwort) = try await URLSession.shared.bytes(for: anfrage)
            guard let h = antwort as? HTTPURLResponse else { return "Nova hat nicht geantwortet." }
            if h.statusCode == 409 { return "Nova beantwortet gerade noch eine andere Frage. Versuch es gleich noch einmal." }
            if h.statusCode == 403 { return "Dieses Gerät ist für Nova nicht freigegeben." }
            guard h.statusCode == 200 else { return "Nova hat gerade ein Problem." }
            var ganz = ""
            for try await zeile in bytes.lines where zeile.hasPrefix("data: ") {
                guard let d = try? JSONSerialization.jsonObject(with: Data(zeile.dropFirst(6).utf8)) as? [String: Any] else { continue }
                if let t = d["teil"] as? String { ganz += t }
                if d["fehler"] != nil && ganz.isEmpty { return "Das hat gerade nicht geklappt." }
            }
            return ganz
        }
        let wecker = Task { try await Task.sleep(nanoseconds: 25_000_000_000); arbeit.cancel() }
        defer { wecker.cancel() }
        do {
            let roh = try await arbeit.value
            let fertig = sprechbar(roh)
            return fertig.isEmpty ? "Nova hat keine Antwort gegeben." : fertig
        } catch {
            if arbeit.isCancelled { return "Das dauert zu lange für Siri. Frag am besten direkt in der Nova-App." }
            return "Nova ist gerade nicht erreichbar. Ist Tailscale verbunden?"
        }
    }

    /// Markdown zu gesprochenem Text: Links nur mit Namen, ohne Sternchen, Rauten und Aufzählungszeichen, nicht zu lang.
    static func sprechbar(_ t: String) -> String {
        var s = t
        s = s.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[*_`#>]+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*[-•]\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 700, let ende = s.prefix(700).lastIndex(where: { ".!?".contains($0) }) { s = String(s[...ende]) }
        return s
    }
}
