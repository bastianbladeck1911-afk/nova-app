// Nova auf dem Sperrbildschirm und in der Dynamic Island: woran Nova gerade arbeitet – und wann sie dich braucht.
// Farben wie an der Wand: Blau = Nova arbeitet · Orange = Nova braucht dich.
import ActivityKit
import SwiftUI
import WidgetKit

private let blau = Color(red: 0.5, green: 0.69, blue: 1)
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
                DynamicIslandExpandedRegion(.leading) { Zeichen(status: ctx.state.status).font(.title2).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ctx.attributes.projekt).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) { Text(ctx.attributes.auftrag).font(.subheadline.weight(.bold)).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(zeile(ctx.state)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
            } compactLeading: {
                Zeichen(status: ctx.state.status)
            } compactTrailing: {
                Text(kurz(ctx.state)).font(.caption2.weight(.bold)).lineLimit(1).frame(maxWidth: 70)
            } minimal: {
                Zeichen(status: ctx.state.status)
            }
            .widgetURL(URL(string: "nova://auftrag/\(ctx.attributes.aid)"))
            .keylineTint(ctx.state.status == "wartet" ? ruf : blau)
        }
    }

    private func kurz(_ s: NovaArbeitAttributes.ContentState) -> String {
        switch s.status {
        case "laeuft": return "arbeitet"
        case "wartet": return "Frage"
        case "fehler": return "Fehler"
        default: return "fertig"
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

struct Zeichen: View {
    let status: String
    var body: some View {
        switch status {
        case "laeuft": Circle().fill(blau).frame(width: 12, height: 12).shadow(color: blau, radius: 5)
        case "wartet": Circle().fill(ruf).frame(width: 12, height: 12).shadow(color: ruf, radius: 5)
        case "fehler": Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(ruf)
        default: Image(systemName: "checkmark").fontWeight(.heavy).foregroundStyle(tinte)
        }
    }
}

struct SperrAnsicht: View {
    let a: NovaArbeitAttributes
    let s: NovaArbeitAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Zeichen(status: s.status)
                Text((s.status == "wartet" ? "WARTET AUF DICH" : s.status == "laeuft" ? "LÄUFT GERADE" : "NOVA") + " · " + a.projekt.uppercased())
                    .font(.system(size: 12, weight: .heavy)).kerning(1).foregroundStyle(s.status == "wartet" ? ruf : tinte.opacity(0.68)).lineLimit(1)
            }
            Text(a.auftrag).font(.system(size: 17, weight: .heavy)).foregroundStyle(tinte).lineLimit(1)
            Text(zeile(s)).font(.system(size: 15, weight: .medium)).foregroundStyle(tinte.opacity(0.8)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}
