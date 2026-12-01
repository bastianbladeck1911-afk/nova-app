// Aktivität: von links hereinwischen. Was Nova gerade tut (mit aktuellem Schritt), worauf sie wartet (Freigaben mit Antworten)
// und was fertig ist – Erledigtes verschwindet, sobald du das Projekt geöffnet hast.
import SwiftUI

struct AktivitaetAnsicht: View {
    @Environment(NovaStand.self) private var stand
    var schliessen: () -> Void
    var oeffne: (String) -> Void

    private var warten: [Auftrag] { stand.auftraege.filter { $0.status == "wartet" } }
    private var laufen: [Auftrag] { stand.auftraege.filter { $0.status == "laeuft" } }
    private var fertig: [Auftrag] { stand.auftraege.filter { $0.status == "erledigt" || $0.status == "fehler" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Aktivität").font(.largeTitle.weight(.bold))
                Spacer()
                Button { schliessen() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)) }
                    .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Schließen")
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if stand.auftraege.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "checkmark.seal").font(.system(size: 40)).foregroundStyle(.white.opacity(0.5))
                            Text("Gerade ist nichts los.").font(.headline)
                            Text("Was Nova für dich erledigt, erscheint hier – auch Aufträge von der Uhr.")
                                .font(.subheadline).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80).padding(.horizontal, 24)
                    }
                    if !warten.isEmpty { kopf("Wartet auf dich"); ForEach(warten) { WartetKarte(auftrag: $0, oeffne: oeffne) } }
                    if !laufen.isEmpty { kopf("Läuft"); ForEach(laufen) { a in LaeuftKarte(auftrag: a).onTapGesture { oeffne(a.pid) } } }
                    if !fertig.isEmpty { kopf("Fertig"); ForEach(fertig) { a in FertigKarte(auftrag: a).onTapGesture { oeffne(a.pid) } } }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .refreshable { await stand.ladeAuftraege() }
        }
        .foregroundStyle(.white)
    }

    private func kopf(_ t: String) -> some View {
        Text(t).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.55)).padding(.horizontal, 4).padding(.top, 10)
    }
}

private struct Kopfzeile: View {
    let auftrag: Auftrag
    var body: some View {
        HStack(spacing: 6) {
            if auftrag.quelle == "Uhr" { Image(systemName: "applewatch").font(.caption2) }
            Text(auftrag.name).font(.caption.weight(.semibold))
            Spacer()
            if let d = Zeit.lies(auftrag.ende ?? auftrag.beginn) { Text(Zeit.relativ(d)).font(.caption2) }
        }
        .foregroundStyle(.white.opacity(0.6))
    }
}

private struct LaeuftKarte: View {
    let auftrag: Auftrag
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Kopfzeile(auftrag: auftrag)
            Text(auftrag.auftrag).font(.body.weight(.medium)).lineLimit(2)
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(.white)
                Text(auftrag.stand?.isEmpty == false ? auftrag.stand! : "Arbeitet …")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    .contentTransition(.opacity).animation(.smooth, value: auftrag.stand)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.blue.opacity(0.18)), in: .rect(cornerRadius: 20))
    }
}

private struct WartetKarte: View {
    let auftrag: Auftrag
    var oeffne: (String) -> Void
    @Environment(NovaStand.self) private var stand
    @State private var gesendet: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Kopfzeile(auftrag: auftrag)
            Label(auftrag.frage?.text ?? (auftrag.ergebnis ?? "Nova braucht deine Antwort."), systemImage: "questionmark.bubble.fill")
                .font(.body.weight(.semibold)).symbolRenderingMode(.hierarchical)
            if let g = gesendet {
                Label("„\(g)“ gesendet", systemImage: "checkmark").font(.subheadline).foregroundStyle(.green)
            } else if let o = auftrag.frage?.optionen, !o.isEmpty {
                AntwortKnoepfe(optionen: o) { wahl in gesendet = wahl; stand.antworte(auftrag.pid, wahl) }
            }
            Button("Im Chat öffnen") { oeffne(auftrag.pid) }.font(.subheadline).foregroundStyle(.white.opacity(0.8))
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.22)), in: .rect(cornerRadius: 20))
    }
}

private struct FertigKarte: View {
    let auftrag: Auftrag
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: auftrag.status == "fehler" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.title3).foregroundStyle(auftrag.status == "fehler" ? Color.orange : .green)
            VStack(alignment: .leading, spacing: 4) {
                Kopfzeile(auftrag: auftrag)
                Text(auftrag.ergebnis?.isEmpty == false ? auftrag.ergebnis! : auftrag.auftrag).font(.subheadline).lineLimit(3)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .contentShape(.rect)
    }
}

/// Antworten wie bei Claude: Knöpfe zum Antippen (eigene Antwort geht im Chat).
struct AntwortKnoepfe: View {
    let optionen: [String]
    var waehle: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(optionen.enumerated()), id: \.offset) { i, o in
                Button { waehle(o) } label: {
                    HStack {
                        Text(o).font(.body.weight(i == 0 ? .semibold : .regular)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.circle.fill").opacity(i == 0 ? 1 : 0.5)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(i == 0 ? Color(red: 0.04, green: 0.47, blue: 1) : Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.selection, trigger: optionen)
    }
}
