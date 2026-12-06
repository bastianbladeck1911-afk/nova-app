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

    var body: some View {
        NavigationStack {
            List {
                if fehler {
                    Section { Text("Keine Verbindung zum Nova-Server. Ist Tailscale an?").foregroundStyle(.red) }
                }
                if let s = stand {
                    kopf(s)
                    if let e = s.ergebnis {
                        Section("Ergebnis") {
                            zahlen(e)
                            Text("\(e.seiten) Seiten in \(e.dauer) Sekunden geprüft, Stand \(e.zeit) Uhr.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(e.gruppen) { g in
                            Section { GruppeZeile(g: g) }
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
