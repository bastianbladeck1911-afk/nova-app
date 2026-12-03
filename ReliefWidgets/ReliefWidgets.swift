// Nova auf dem Sperrbildschirm und in der Dynamic Island: woran Nova gerade arbeitet – und wann sie dich braucht.
// Zeichen ist die Lichtfuge: warm = Nova arbeitet (sie füllt sich) · orange = Nova braucht dich · grün = fertig.
import ActivityKit
import SwiftUI
import WidgetKit

private let warm = Color(red: 1, green: 0.84, blue: 0.63)
private let gruen = Color(red: 0.59, green: 0.86, blue: 0.63)
private let ruf = Color(red: 1, green: 0.48, blue: 0.3)
private let putz = Color(red: 27 / 255, green: 26 / 255, blue: 25 / 255)
private let tinte = Color(red: 241 / 255, green: 236 / 255, blue: 228 / 255)

@main
struct ReliefWidgets: WidgetBundle {
    var body: some Widget { NovaArbeitLive() }
}

struct NovaArbeitLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NovaArbeitAttributes.self) { ctx in
            SperrAnsicht(a: ctx.attributes, s: ctx.state)
                .activityBackgroundTint(putz.opacity(0.92))
                .activitySystemActionForegroundColor(tinte)
                .widgetURL(URL(string: "nova://auftrag/\(ctx.attributes.aid)"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Fuge(s: ctx.state, breite: 44).padding(.leading, 12).padding(.top, 8) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ctx.attributes.projekt).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.trailing, 12).padding(.top, 8)          // sonst schneidet die runde Ecke den Namen an
                }
                DynamicIslandExpandedRegion(.center) { Text(ctx.attributes.auftrag).font(.subheadline.weight(.bold)).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(zeile(ctx.state)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 4)
                }
            } compactLeading: {
                Fuge(s: ctx.state, breite: 30).padding(.leading, 3)
            } compactTrailing: {
                Rechts(s: ctx.state)
            } minimal: {
                Fuge(s: ctx.state, breite: 20)
            }
            .widgetURL(URL(string: "nova://auftrag/\(ctx.attributes.aid)"))
            .keylineTint(farbe(ctx.state.status))
        }
    }
}

private func zeile(_ s: NovaArbeitAttributes.ContentState) -> String {
    switch s.status {
    case "laeuft": return s.stand.isEmpty ? "Nova arbeitet …" : s.stand
    case "wartet": return s.ergebnis ?? "Nova braucht deine Antwort."
    case "fehler": return s.ergebnis ?? "Das hat nicht geklappt."
    default: return s.ergebnis ?? "Fertig."
    }
}

private func farbe(_ status: String) -> Color {
    switch status {
    case "laeuft": return warm
    case "erledigt": return gruen
    default: return ruf
    }
}

/// Die Lichtfuge: eine dunkle Rille, in der das Licht steht. Beim Arbeiten bis zum Fortschritt, sonst ganz.
struct Fuge: View {
    let s: NovaArbeitAttributes.ContentState
    var breite: CGFloat
    var body: some View {
        let anteil = s.status == "laeuft" ? CGFloat(min(100, max(0, s.prozent ?? 0))) / 100 : 1
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.14))
            Capsule().fill(farbe(s.status))
                .frame(width: max(6, (breite - 4) * anteil), height: 6)
                .shadow(color: farbe(s.status).opacity(0.9), radius: 4)
                .padding(.horizontal, 2)
        }
        .frame(width: breite, height: 10)
        .accessibilityLabel(s.status == "laeuft" ? "Nova arbeitet" : s.status == "wartet" ? "Nova hat eine Frage" : s.status == "fehler" ? "Fehler" : "Fertig")
    }
}

/// Rechte Seite der kompakten Insel: Prozent mit Ring, „Frage“, Haken oder „Fehler“.
struct Rechts: View {
    let s: NovaArbeitAttributes.ContentState
    var body: some View {
        switch s.status {
        case "laeuft":
            if let p = s.prozent {
                HStack(spacing: 5) {
                    Text("\(p) %").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(tinte)
                    ZStack {
                        Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
                        Circle().trim(from: 0, to: CGFloat(min(100, max(0, p))) / 100).stroke(warm, lineWidth: 2.5).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 14, height: 14)
                }
            } else {
                Text("arbeitet").font(.caption2.weight(.bold)).foregroundStyle(tinte)
            }
        case "wartet": Text("Frage").font(.caption2.weight(.heavy)).foregroundStyle(ruf)
        case "fehler": Text("Fehler").font(.caption2.weight(.heavy)).foregroundStyle(ruf)
        default: Image(systemName: "checkmark").font(.caption.weight(.heavy)).foregroundStyle(gruen)
        }
    }
}

/// Karte auf dem Sperrbildschirm: links das Zeichen, groß das Wesentliche (Schritt, Frage oder Ergebnis),
/// unten die Lichtfuge über die ganze Breite, dahinter warmer Putz.
struct SperrAnsicht: View {
    let a: NovaArbeitAttributes
    let s: NovaArbeitAttributes.ContentState

    private var wort: String {
        switch s.status {
        case "laeuft": return s.prozent.map { "\($0) %" } ?? "arbeitet"
        case "wartet": return "Deine Antwort"
        case "fehler": return "Fehler"
        default: return "Fertig"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image("Zeichen").resizable().frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.55), radius: 5, x: 2, y: 4)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Nova · " + a.projekt).font(.system(size: 13, weight: .semibold)).foregroundStyle(tinte.opacity(0.6)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(wort).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(farbe(s.status))
                    }
                    Text(zeile(s)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tinte).lineLimit(2)
                    Text(s.status == "wartet" ? "Tippen zum Antworten" : a.auftrag)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(tinte.opacity(0.6)).lineLimit(1)
                }
            }
            GeometryReader { g in Fuge(s: s, breite: g.size.width) }
                .frame(height: 10)
        }
        .padding(16)
        .background(Image("Putz").resizable().scaledToFill().accessibilityHidden(true))
    }
}
