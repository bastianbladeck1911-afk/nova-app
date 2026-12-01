// Projekte: Liste in Glas auf dem gedimmten Himmel; ein Projekt hat Chat, Meldungen, Routinen und Notizen.
import SwiftUI

struct ProjekteAnsicht: View {
    @Environment(NovaStand.self) private var stand
    @State private var neuFrage = false
    @Namespace private var zoom
    @State private var neuName = ""

    var body: some View {
        @Bindable var stand = stand
        NavigationStack(path: $stand.projektPfad) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 12, alignment: .top)], spacing: 12) {   // iPad: mehrere Spalten
                    ForEach(stand.projekte) { p in
                        NavigationLink(value: p) {
                            ProjektKarte(projekt: p).matchedTransitionSource(id: p.id, in: zoom)
                        }
                        .buttonStyle(.plain)
                        .einschweben()
                    }
                    if stand.projekte.isEmpty {
                        ContentUnavailableView("Noch keine Projekte", systemImage: "square.stack", description: Text("Leg oben rechts ein neues an."))
                            .padding(.top, 60)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .wischWechsel(rechts: .zuhause)
            .refreshable { await stand.aktualisiere() }
            .background { ProjektGrund() }
            .navigationTitle("Projekte")
            .navigationDestination(for: Projekt.self) { p in
                ProjektAnsicht(projekt: p).navigationTransition(.zoom(sourceID: p.id, in: zoom))     // Karte wächst in das Projekt
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { neuName = ""; neuFrage = true } label: { Image(systemName: "plus") }.accessibilityLabel("Neues Projekt")
                }
            }
            .alert("Neues Projekt", isPresented: $neuFrage) {
                TextField("Name", text: $neuName)
                Button("Abbrechen", role: .cancel) {}
                Button("Anlegen") { Task { await lege(neuName) } }
            }
            .onAppear { oeffneAusStart() }
            .onChange(of: stand.projekte) { oeffneAusStart() }
        }
        .foregroundStyle(.white)
    }

    private func lege(_ name: String) async {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        struct Neu: Decodable { var id: String }
        if let r = try? await Dienst.shared.schicke("/api/projekte", ["name": n, "beschreibung": ""], als: Neu.self) {
            await stand.aktualisiere()
            if let p = stand.projekte.first(where: { $0.id == r.id }) { stand.projektPfad = [p] }
        }
    }

    /// Für die Bilder aus dem Simulator: „-Projekt nova“ öffnet gleich ein Projekt.
    private func oeffneAusStart() {
        let a = ProcessInfo.processInfo.arguments
        guard Zeit.demo, let i = a.firstIndex(of: "-Projekt"), i + 1 < a.count,
              let p = stand.projekte.first(where: { $0.id == a[i + 1] }), stand.projektPfad.isEmpty else { return }
        stand.projektPfad = [p]
    }
}

struct ProjektKarte: View {
    let projekt: Projekt
    @Environment(NovaStand.self) private var stand
    private var auftrag: Auftrag? { stand.auftraege.first { $0.pid == projekt.id && ($0.status == "laeuft" || $0.status == "wartet") } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(projekt.name).font(.title3.weight(.semibold))
                Spacer()
                if let z = projekt.zuletzt.flatMap(Zeit.lies) {
                    Text(Zeit.relativ(z)).font(.footnote).foregroundStyle(.white.opacity(0.55))
                }
            }
            if let l = projekt.letzte, !l.isEmpty {
                Text(ohneFormatierung(l)).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
            } else if let b = projekt.beschreibung, !b.isEmpty {
                Text(b).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
            }
            if let a = auftrag {                            // Nova arbeitet hier gerade oder wartet auf dich
                HStack(spacing: 8) {
                    if a.status == "laeuft" {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text(a.stand?.isEmpty == false ? a.stand! : "Nova arbeitet …").lineLimit(1)
                    } else {
                        Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
                        Text("Wartet auf deine Antwort").lineLimit(1)
                    }
                }
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill((a.status == "laeuft" ? Color.cyan : .orange).opacity(0.18)))
                .padding(.top, 4)
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .contentShape(.rect(cornerRadius: 24))
    }
}
