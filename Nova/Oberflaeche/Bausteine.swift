// Wiederkehrende Bausteine: Abschnittsüberschrift, Glas-Gruppe mit Zeilen, Symbol-Kachel.
import SwiftUI

struct Abschnitt<Rechts: View>: View {
    let titel: String
    @ViewBuilder var rechts: Rechts
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titel).font(.title3.weight(.semibold))
            Spacer()
            rechts
        }
        .padding(.horizontal, 4).padding(.top, 18).padding(.bottom, 2)
    }
}
extension Abschnitt where Rechts == EmptyView {
    init(_ titel: String) { self.titel = titel; self.rechts = EmptyView() }
}

struct GlasGruppe<Inhalt: View>: View {
    @ViewBuilder var inhalt: Inhalt
    var body: some View {
        VStack(spacing: 0) { inhalt }
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .einschweben()
    }
}

/// Eine Zeile in einer Glas-Gruppe; der Trenner beginnt erst nach der Kachel (wie bei Apple).
struct Zeile<Inhalt: View>: View {
    var trenner = false
    var einzug: CGFloat = 62
    @ViewBuilder var inhalt: Inhalt
    var body: some View {
        VStack(spacing: 0) {
            if trenner { Divider().overlay(.white.opacity(0.12)).padding(.leading, einzug) }
            HStack(spacing: 14) { inhalt }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
    }
}

struct Kachel: View {
    let symbol: String
    let farbe: Color
    var groesse: CGFloat = 32
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: groesse * 0.47, weight: .semibold)).foregroundStyle(.white)
            .frame(width: groesse, height: groesse)
            .background(farbe.gradient, in: .rect(cornerRadius: groesse * 0.25))
    }
}

struct Pfeil: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.4))
    }
}

/// Wetterlage (deutscher Text von Open-Meteo) als SF Symbol.
func wetterSymbol(_ lage: String?) -> String {
    let l = (lage ?? "").lowercased()
    let nacht = !(6..<18).contains(Calendar.current.component(.hour, from: Zeit.jetzt()))
    if l.contains("gewitter") { return "cloud.bolt.rain.fill" }
    if l.contains("schnee") { return "cloud.snow.fill" }
    if l.contains("regen") || l.contains("schauer") { return "cloud.rain.fill" }
    if l.contains("niesel") { return "cloud.drizzle.fill" }
    if l.contains("nebel") { return "cloud.fog.fill" }
    if l.contains("bedeckt") { return "cloud.fill" }
    if l.contains("bewölkt") || l.contains("wolkig") { return nacht ? "cloud.moon.fill" : "cloud.sun.fill" }
    return nacht ? "moon.stars.fill" : "sun.max.fill"
}

func gruss() -> String {
    switch Calendar.current.component(.hour, from: Zeit.jetzt()) {
    case 5..<11: return "Guten Morgen"
    case 11..<17: return "Guten Tag"
    case 17..<22: return "Guten Abend"
    default: return "Gute Nacht"
    }
}
