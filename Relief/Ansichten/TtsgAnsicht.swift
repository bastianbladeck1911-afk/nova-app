import SwiftUI

/// TTSG-Website: Knopf „Jetzt prüfen“ startet die ausführliche Prüfung auf dem Nova-Server und zeigt das Ergebnis.
/// Die Prüfung ruft die Seiten nur ab wie ein Besucher; sie sendet nichts ab und ändert nichts.
struct TtsgAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @Environment(\.openURL) private var oeffne
    @Environment(\.scenePhase) private var phase
    @State private var stand: TtsgStand? = nil
    @State private var fehler = false
    @State private var startet = false
    @State private var sendet = false
    @State private var frageOffen = false
    @State private var wunsch: TtsgWunsch? = nil
    @State private var auftragFehler: String? = nil

    var body: some View {
        NavigationStack {
            List {
                if fehler {
                    Section { Text("Keine Verbindung zum Nova-Server. Ist Tailscale an?").foregroundStyle(.red) }
                }
                if let m = auftragFehler {
                    Section { Text(m).font(.subheadline).foregroundStyle(Color.red) }
                }
                if let s = stand {
                    kopf(s)
                    if let liste = s.auftraege, !liste.isEmpty {
                        Section("Aufträge") {
                            ForEach(Array(liste.reversed())) { a in
                                AuftragZeile(a: a, gesperrt: sendet) { nummer in
                                    Task { await sende("ttsg/auftrag/zurueck", ["id": nummer]) }
                                }
                            }
                        }
                    }
                    if let e = s.ergebnis {
                        Section("Ergebnis") {
                            zahlen(e)
                            Text("\(e.seiten) Seiten in \(e.dauer) Sekunden geprüft, Stand \(e.zeit) Uhr.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(e.gruppen) { g in
                            Section {
                                GruppeZeile(g: g, gesperrt: sendet, beheben: { p in
                                    wunsch = TtsgWunsch(gruppe: g.name, text: p.text)
                                    frageOffen = true
                                }, zurueck: { nummer in
                                    Task { await sende("ttsg/auftrag/zurueck", ["id": nummer]) }
                                })
                            }
                        }
                        Section {
                            ForEach(e.nicht_geprueft, id: \.self) { Text($0).font(.subheadline) }
                        } header: {
                            Text("Nicht Teil der Prüfung")
                        } footer: {
                            Text("Das muss weiter von Hand angesehen werden.")
                        }
                    } else if !s.laeuft {
                        Section { Text("Noch keine Prüfung gelaufen.") }
                    }
                } else if !fehler {
                    ProgressView()
                }
            }
            .navigationTitle("TTSG-Website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
            .refreshable { await lade() }
            .confirmationDialog("Nova soll das beheben?", isPresented: $frageOffen, titleVisibility: .visible) {
                Button("Beheben lassen") {
                    if let w = wunsch {
                        Task { await sende("ttsg/auftrag", ["gruppe": w.gruppe, "text": w.text]) }
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Nova prüft es und behebt es, sobald du sie im Chat rufst. Vorher wird gesichert.")
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await lade()
                    try? await Task.sleep(for: .seconds(stand?.laeuft == true ? 2 : 20))
                }
            }
        }
    }

    @ViewBuilder
    private func kopf(_ s: TtsgStand) -> some View {
        Section {
            Button {
                Task { await starte() }
            } label: {
                HStack {
                    if s.laeuft || startet { ProgressView() }
                    Text(s.laeuft || startet ? "Prüfung läuft …" : "Jetzt prüfen").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(s.laeuft || startet)
            if let a = s.adresse, !a.isEmpty, let url = URL(string: a) {
                Button("Website öffnen") { oeffne(url) }
            }
        } footer: {
            Text("Der Nova-Server ruft alle Seiten ab wie ein Besucher. Es wird nichts abgesendet und nichts geändert. Der Besucherzähler zählt die Prüfung nicht mit.")
        }
    }

    private func zahlen(_ e: TtsgErgebnis) -> some View {
        HStack(spacing: 0) {
            Zahl(wert: e.zahl.gut, wort: "in Ordnung", farbe: .green)
            Zahl(wert: e.zahl.warn, wort: "Hinweise", farbe: .orange)
            Zahl(wert: e.zahl.schlecht, wort: "Fehler", farbe: .red)
        }
        .accessibilityElement(children: .combine)
    }

    private func lade() async {
        do {
            stand = try await Verbindung.uebersicht("ttsg.json", als: TtsgStand.self)
            fehler = false
        } catch {
            if !Task.isCancelled { fehler = true }
        }
    }

    private func starte() async {
        startet = true
        defer { startet = false }
        do {
            stand = try await Verbindung.uebersichtStarten("ttsg/pruefen", als: TtsgStand.self)
            fehler = false
        } catch {
            fehler = true
        }
    }

    /// Auftrag anlegen oder zurückziehen; die Antwort ist der neue Stand.
    private func sende(_ datei: String, _ daten: [String: String]) async {
        if sendet { return }
        sendet = true
        defer { sendet = false }
        do {
            stand = try await Verbindung.uebersichtSenden(datei, daten, als: TtsgStand.self)
            auftragFehler = nil
        } catch {
            auftragFehler = "Das hat nicht geklappt. Bitte neu prüfen und noch einmal versuchen. Ist Tailscale an?"
        }
    }
}

/// Der Punkt, nach dem im Bestätigungsdialog gefragt wird.
private struct TtsgWunsch {
    let gruppe: String
    let text: String
}

private struct AuftragZeile: View {
    let a: TtsgAuftrag
    let gesperrt: Bool
    let zurueck: (String) -> Void

    private var wort: String {
        switch a.status {
        case "erledigt": return "Erledigt"
        case "nicht_moeglich": return "Nicht möglich"
        default: return "Wartet auf Nova"
        }
    }

    private var symbol: String {
        switch a.status {
        case "erledigt": return "checkmark.circle.fill"
        case "nicht_moeglich": return "xmark.circle.fill"
        default: return "clock"
        }
    }

    private var farbe: Color {
        switch a.status {
        case "erledigt": return Color.green
        case "nicht_moeglich": return Color.red
        default: return Color.orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(a.text).font(.subheadline)
            HStack(spacing: 8) {
                Label(wort, systemImage: symbol).font(.footnote).foregroundStyle(farbe)
                Spacer(minLength: 8)
                if a.status == "wartet" {
                    Button("Zurückziehen") { zurueck(a.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(gesperrt)
                }
            }
            if a.status != "wartet", let t = a.antwort, !t.isEmpty {
                Text(t).font(.footnote).foregroundStyle(Color.secondary)
            }
        }
    }
}

private struct Zahl: View {
    let wert: Int
    let wort: String
    let farbe: Color

    var body: some View {
        VStack(spacing: 2) {
            Text("\(wert)").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(farbe)
            Text(wort).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct GruppeZeile: View {
    let g: TtsgGruppe
    let gesperrt: Bool
    let beheben: (TtsgPunkt) -> Void
    let zurueck: (String) -> Void

    private var farbe: Color {
        if g.punkte.contains(where: { $0.status == "schlecht" }) { return Color.red }
        if g.punkte.contains(where: { $0.status == "warn" }) { return Color.orange }
        return Color.green
    }

    private func symbol(_ status: String) -> String {
        switch status {
        case "gut": "checkmark.circle.fill"
        case "warn": "exclamationmark.triangle.fill"
        default: "xmark.octagon.fill"
        }
    }

    private func punktfarbe(_ status: String) -> Color {
        switch status {
        case "gut": Color.green
        case "warn": Color.orange
        default: Color.red
        }
    }

    var body: some View {
        DisclosureGroup {
            ForEach(g.punkte) { p in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol(p.status))
                            .foregroundStyle(punktfarbe(p.status))
                            .accessibilityHidden(true)
                        Text(p.text).font(.subheadline)
                    }
                    if let h = p.hilfe, !h.isEmpty {
                        Text(h).font(.footnote).foregroundStyle(.secondary).padding(.leading, 26)
                    }
                    if p.status != "gut" {
                        if let a = p.auftrag {
                            if a.status == "wartet" {
                                HStack(spacing: 8) {
                                    Label("Wartet auf Nova", systemImage: "clock").font(.footnote).foregroundStyle(Color.orange)
                                    Spacer(minLength: 8)
                                    Button("Zurückziehen") { zurueck(a.id) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .disabled(gesperrt)
                                }
                                .padding(.leading, 26)
                            } else {
                                Label("Nicht möglich", systemImage: "xmark.circle.fill").font(.footnote).foregroundStyle(Color.red)
                                    .padding(.leading, 26)
                                if let t = a.antwort, !t.isEmpty {
                                    Text(t).font(.footnote).padding(.leading, 26)
                                }
                            }
                        } else {
                            Button("Beheben lassen") { beheben(p) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(gesperrt)
                                .padding(.leading, 26)
                                .padding(.top, 2)
                        }
                    }
                }
            }
        } label: {
            HStack {
                Circle().fill(farbe).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(g.name)
                Spacer()
                Text("\(g.punkte.count)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
