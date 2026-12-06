import SwiftUI

/// Verbindungsbaum: Nova-Server in der Mitte, darunter Dienste und Zugänge. Nur Anzeige echter Stände vom Server.
/// Rechte je KI (nur lesen / ändern) lassen sich noch nicht einstellen und werden deshalb auch nicht angezeigt.
struct VerbindungenAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @Environment(\.scenePhase) private var phase
    @State private var stand: SystemStand? = nil
    @State private var tresor: TresorStand? = nil
    @State private var fehler = false

    var body: some View {
        NavigationStack {
            List {
                if fehler {
                    Section { Text("Keine Verbindung zum Nova-Server. Ist Tailscale an?").foregroundStyle(.red) }
                }
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "server.rack").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.blue, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nova-Server").font(.headline)
                            Text("Hier laufen alle Dienste und der Tresor.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if let s = stand {
                    Section("Dienste") {
                        ForEach(s.zeilen) { z in
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.turn.down.right").font(.footnote).foregroundStyle(.tertiary).accessibilityHidden(true)
                                Circle().fill(farbe(z.status)).frame(width: 10, height: 10).accessibilityHidden(true)
                                Text(z.name ?? z.id)
                                Spacer(minLength: 8)
                                Text(z.wort).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if let t = tresor, !t.fehler {
                    Section {
                        ForEach(t.zugaenge) { z in
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.turn.down.right").font(.footnote).foregroundStyle(.tertiary).accessibilityHidden(true)
                                Image(systemName: z.symbol ?? "key.fill").foregroundStyle(Color(hex: z.farbe))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(z.name)
                                    Text(z.darf).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text("Zugänge im Tresor")
                    } footer: {
                        Text("Nova und Claude benutzen diese Zugänge, ohne das Passwort zu sehen. Welche KI was darf, lässt sich noch nicht einzeln einstellen; das kommt später.")
                    }
                }
                if stand == nil && !fehler { ProgressView() }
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

    private func farbe(_ status: String) -> Color {
        switch status {
        case "gut": .green
        case "kaputt": .red
        default: .orange
        }
    }

    private func lade() async {
        do {
            stand = try await Verbindung.uebersicht("status.json", als: SystemStand.self)
            tresor = try? await Verbindung.uebersicht("tresor.json", als: TresorStand.self)
            fehler = false
        } catch {
            if !Task.isCancelled { fehler = true }
        }
    }
}
