import SwiftUI

/// Verbindungen: welche KI und welcher Dienst worauf zugreifen darf. Nur Anzeige der Rechteliste des Nova-Servers.
struct VerbindungenAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @Environment(\.scenePhase) private var phase
    @State private var stand: VerbindungenStand? = nil
    @State private var fehler = false

    var body: some View {
        NavigationStack {
            List {
                if fehler {
                    Section { Text("Keine Verbindung zum Nova-Server. Ist Tailscale an?").foregroundStyle(Color.red) }
                }
                if let s = stand {
                    let kis: [VerbindungKnoten] = s.knoten.filter { $0.art == "ki" }
                    let dienste: [VerbindungKnoten] = s.knoten.filter { $0.art != "ki" }
                    Section("KIs") {
                        if kis.isEmpty { Text("Nichts eingetragen").foregroundStyle(Color.secondary) }
                        ForEach(kis) { k in KnotenReihe(k: k) }
                    }
                    Section {
                        if dienste.isEmpty { Text("Nichts eingetragen").foregroundStyle(Color.secondary) }
                        ForEach(dienste) { k in KnotenReihe(k: k) }
                    } header: {
                        Text("Dienste und Zugänge")
                    } footer: {
                        Text("Blau: nur lesen. Orange: darf etwas ändern. Das ist die Rechteliste des Nova-Servers; einzeln einstellen lässt sie sich noch nicht.")
                    }
                } else if !fehler {
                    ProgressView()
                }
            }
            .navigationTitle("Verbindungen")
            .navigationBarTitleDisplayMode(.inline)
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

    private func lade() async {
        do {
            stand = try await Verbindung.uebersicht("verbindungen.json", als: VerbindungenStand.self)
            fehler = false
        } catch {
            if !Task.isCancelled { fehler = true }
        }
    }
}

private struct KnotenReihe: View {
    let k: VerbindungKnoten

    private var statuswort: String {
        switch k.status {
        case "verbunden": return "Verbunden"
        case "geplant": return "Geplant"
        default: return "Nicht angeschlossen"
        }
    }

    private var statusfarbe: Color {
        k.status == "verbunden" ? Color.green : Color.secondary
    }

    private var rechte: [VerbindungRecht] { k.rechte ?? [] }

    var body: some View {
        DisclosureGroup {
            if let t = k.text, !t.isEmpty {
                Text(t).font(.subheadline)
            }
            if rechte.isEmpty {
                Text("Keine Rechte eingetragen").font(.footnote).foregroundStyle(Color.secondary)
            }
            ForEach(Array(rechte.enumerated()), id: \.offset) { paar in
                RechtZeile(r: paar.element)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: k.symbol ?? "circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 30, height: 30)
                    .background(Color(hex: k.farbe), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .accessibilityHidden(true)
                Text(k.name)
                Spacer(minLength: 8)
                Text(statuswort).font(.subheadline).foregroundStyle(statusfarbe)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct RechtZeile: View {
    let r: VerbindungRecht

    private var symbol: String {
        switch r.recht {
        case "lesen": return "eye.fill"
        case "aendern": return "pencil.circle.fill"
        default: return "nosign"
        }
    }

    private var wort: String {
        switch r.recht {
        case "lesen": return "Nur lesen"
        case "aendern": return "Darf ändern"
        default: return "Kein Zugriff"
        }
    }

    private var farbe: Color {
        switch r.recht {
        case "lesen": return Color.blue
        case "aendern": return Color.orange
        default: return Color(red: 0.62, green: 0.42, blue: 0.42)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(farbe)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(r.was).font(.subheadline)
            Spacer(minLength: 8)
            Text(wort).font(.footnote).foregroundStyle(farbe)
        }
        .accessibilityElement(children: .combine)
    }
}
