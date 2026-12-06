import SwiftUI

/// Übersicht des Nova-Servers als schlichte Apple-Liste: jede Zeile lässt sich aufklappen und erklärt sich in einfacher Sprache.
struct SystemAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @Environment(\.scenePhase) private var phase
    @State private var stand: SystemStand? = nil
    @State private var fehler = false

    var body: some View {
        NavigationStack {
            List {
                if fehler {
                    Section {
                        Text(stand.map { "Keine Verbindung zum Nova-Server. Die Liste ist von \($0.zeit) Uhr. Ist Tailscale an?" }
                             ?? "Keine Verbindung zum Nova-Server. Ist Tailscale an?")
                            .foregroundStyle(.red)
                    }
                }
                if let s = stand {
                    let kaputt = s.zeilen.filter { $0.status == "kaputt" }
                    let offen = s.zeilen.filter { $0.status == "offen" || $0.status == "unbekannt" }
                    let gut = s.zeilen.filter { $0.status == "gut" }
                    Section("Kaputt") {
                        if kaputt.isEmpty { Text("Nichts bekannt") }
                        ForEach(kaputt) { SystemReihe(z: $0) }
                    }
                    if !offen.isEmpty {
                        Section("Zu erledigen") { ForEach(offen) { SystemReihe(z: $0) } }
                    }
                    Section("Verfügbar") { ForEach(gut.filter { !hinten($0) }) { SystemReihe(z: $0) } }
                    Section {
                        ForEach(gut.filter { hinten($0) }) { SystemReihe(z: $0) }
                    } header: {
                        Text("Speicher und Sicherung")
                    } footer: {
                        Text("Stand \(s.zeit) Uhr. Anmeldungen bei Konten werden nicht geprüft.")
                    }
                    Section {
                        NavigationLink { TresorAnsicht() } label: { Label("Tresor", systemImage: "key.fill") }
                    }
                } else if !fehler {
                    ProgressView()
                }
            }
            .navigationTitle("Übersicht")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
            .refreshable { await lade() }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await lade()
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        }
    }

    private func hinten(_ z: SystemZeile) -> Bool { ["speicher", "sicherung", "icloud"].contains(z.id) }

    private func lade() async {
        do {
            stand = try await Verbindung.uebersicht("status.json", als: SystemStand.self)
            fehler = false
        } catch {
            if !Task.isCancelled { fehler = true }
        }
    }
}

private struct SystemReihe: View {
    let z: SystemZeile

    var body: some View {
        DisclosureGroup {
            Erklaerung(frage: "Wofür ist das?", antwort: z.wofuer)
            Erklaerung(frage: "Wenn es ausfällt", antwort: z.ausfall)
            Erklaerung(frage: "Musst du etwas tun?", antwort: z.tun)
        } label: {
            HStack(spacing: 12) {
                Zeichen(symbol: z.symbol ?? "circle.fill", farbe: z.status == "kaputt" ? .red : Color(hex: z.farbe))
                VStack(alignment: .leading, spacing: 2) {
                    Text(z.name ?? z.id)
                    Text(z.unter).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(z.wort).font(.subheadline).foregroundStyle(wortfarbe)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var wortfarbe: Color {
        switch z.status {
        case "gut": .green
        case "kaputt": .red
        default: .orange
        }
    }
}

struct TresorAnsicht: View {
    @Environment(\.openURL) private var oeffne
    @State private var stand: TresorStand? = nil
    @State private var fehler = false
    @State private var kurzbefehlFehlt = false

    var body: some View {
        List {
            if let offen = stand?.offen, !offen.isEmpty {
                Section {
                    ForEach(offen) { o in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(o.name).font(.headline)
                            Text(o.wofuer).font(.subheadline)
                            Text("\(o.recht) · \(o.felder)").font(.footnote).foregroundStyle(.secondary)
                            Button("Eintragen") {
                                if let ziel = eingabeAdresse(o.link) { oeffne(ziel) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Fehlt noch")
                } footer: {
                    Text("Nova braucht diese Zugänge für einen Auftrag. Du tippst auf „Eintragen“ und gibst nur deine Zugangsdaten ein. Sie gehen direkt in den Tresor, Nova sieht sie nie.")
                }
            }
            Section {
                if fehler { Text("Der Tresor antwortet gerade nicht.").foregroundStyle(.red) }
                if let s = stand {
                    if s.zugaenge.isEmpty { Text("Noch keine Zugänge") }
                    ForEach(s.zugaenge) { z in
                        DisclosureGroup {
                            Erklaerung(frage: "Wofür ist das?", antwort: z.wofuer)
                            Erklaerung(frage: "Was darf damit gemacht werden?", antwort: "\(z.darf), nur bei fest eingetragenen Zielen (\(z.ziele)).")
                            Erklaerung(frage: "Wer darf ihn benutzen?", antwort: "Nova und Claude auf dem Nova-Server. Einzeln pro KI lässt sich das noch nicht einstellen.")
                            Erklaerung(frage: "Kann man das Passwort ansehen?", antwort: "Nein.")
                        } label: {
                            HStack(spacing: 12) {
                                Zeichen(symbol: z.symbol ?? "key.fill", farbe: Color(hex: z.farbe))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(z.name)
                                    Text("Zuletzt benutzt: \(z.zuletzt)").font(.footnote).foregroundStyle(.secondary)
                                    if !z.warnung.isEmpty { Text(z.warnung).font(.footnote).foregroundStyle(.orange) }
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } else if !fehler {
                    ProgressView()
                }
            } header: {
                Text("Zugänge")
            } footer: {
                Text("Nova und die KIs benutzen diese Zugänge, ohne das Passwort zu sehen. Fehlt für einen Auftrag ein Zugang, steht er oben unter „Fehlt noch“.")
            }

            Section {
                Button("Apple Passwörter öffnen") {
                    guard let ziel = URL(string: "shortcuts://run-shortcut?name=Passw%C3%B6rter%20%C3%B6ffnen") else { return }
                    oeffne(ziel) { geklappt in if !geklappt { kurzbefehlFehlt = true } }
                }
            } header: {
                Text("Deine eigenen Passwörter")
            } footer: {
                Text("Einmal einrichten: In „Kurzbefehle“ die Aktion „App öffnen“ mit der App „Passwörter“ anlegen und genau „Passwörter öffnen“ nennen. Der Tresor liest deine Apple-Passwörter nicht.")
            }

            Section("Aufräumen") {
                Text("1. In „Passwörter“ den Bereich „Sicherheit“ öffnen")
                Text("2. Zuerst geleakte ändern, dann doppelt benutzte und schwache")
                Text("3. Alte Zugänge löschen, die du nicht mehr brauchst")
            }
        }
        .navigationTitle("Tresor")
        .alert("Kurzbefehle ließ sich nicht öffnen", isPresented: $kurzbefehlFehlt) { Button("OK", role: .cancel) {} }
        .task { await lade() }
        .refreshable { await lade() }
    }

    /// Der Link kommt vom Server, wird aber nie blind geöffnet: nur genau die erwartete Form, und die Adresse muss auf demselben Rechner bleiben.
    private func eingabeAdresse(_ link: String) -> URL? {
        guard link.range(of: "^zugang/[0-9]{14}-[0-9]{1,4}/[0-9a-f]{32}$", options: .regularExpression) != nil,
              let basis = Verbindung.basis, let ziel = URL(string: "/" + link, relativeTo: basis)?.absoluteURL,
              ziel.scheme == basis.scheme, ziel.host == basis.host, ziel.port == basis.port else { return nil }
        return ziel
    }

    private func lade() async {
        do {
            let s = try await Verbindung.uebersicht("tresor.json", als: TresorStand.self)
            fehler = s.fehler
            stand = s.fehler ? nil : s
        } catch {
            if !Task.isCancelled { fehler = true }
        }
    }
}

private struct Zeichen: View {
    let symbol: String
    let farbe: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(farbe, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct Erklaerung: View {
    let frage: String
    let antwort: String?

    var body: some View {
        if let antwort {
            VStack(alignment: .leading, spacing: 3) {
                Text(frage).font(.footnote).foregroundStyle(.secondary)
                Text(antwort).font(.subheadline)
            }
        }
    }
}

extension Color {
    /// „#rrggbb“ vom Server; alles andere wird grau.
    init(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let w = UInt32(hex.dropFirst(), radix: 16) else {
            self = .gray
            return
        }
        // Schwarze Zeichen wären im Dunkelmodus unsichtbar
        if w == 0 { self = Color(white: 0.2); return }
        self = Color(red: Double((w >> 16) & 255) / 255, green: Double((w >> 8) & 255) / 255, blue: Double(w & 255) / 255)
    }
}
