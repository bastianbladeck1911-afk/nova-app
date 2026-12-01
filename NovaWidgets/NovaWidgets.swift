// Nova in der Dynamic Island und auf dem Sperrbildschirm: woran Nova gerade arbeitet, Schritt für Schritt – und wann sie fertig ist.
import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NovaWidgets: WidgetBundle {
    var body: some Widget { NovaArbeitLive() }
}

struct NovaArbeitLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NovaArbeitAttributes.self) { ctx in
            SperrAnsicht(a: ctx.attributes, s: ctx.state)
                .activityBackgroundTint(Color(red: 0.08, green: 0.1, blue: 0.18).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "nova://projekt/\(ctx.attributes.pid)"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Symbol(status: ctx.state.status).font(.title2).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ctx.attributes.projekt).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.attributes.auftrag).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(zeile(ctx.state)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                        .contentTransition(.opacity)
                }
            } compactLeading: {
                Symbol(status: ctx.state.status)
            } compactTrailing: {
                Text(kurz(ctx.state)).font(.caption2.weight(.semibold)).lineLimit(1).frame(maxWidth: 70)
            } minimal: {
                Symbol(status: ctx.state.status)
            }
            .widgetURL(URL(string: "nova://projekt/\(ctx.attributes.pid)"))
            .keylineTint(.cyan)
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
    private func kurz(_ s: NovaArbeitAttributes.ContentState) -> String {
        switch s.status { case "laeuft": "arbeitet"; case "wartet": "Frage"; case "fehler": "Fehler"; default: "fertig" }
    }
}

struct Symbol: View {
    let status: String
    var body: some View {
        switch status {
        case "laeuft": Image(systemName: "sparkles").foregroundStyle(.cyan).symbolEffect(.pulse)
        case "wartet": Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
        case "fehler": Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        default: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }
}

struct SperrAnsicht: View {
    let a: NovaArbeitAttributes
    let s: NovaArbeitAttributes.ContentState
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Symbol(status: s.status).font(.system(size: 28))
                .frame(width: 44, height: 44).background(Circle().fill(.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Nova · \(a.projekt)").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    if s.status == "laeuft" { ProgressView().controlSize(.mini).tint(.white) }
                }
                Text(a.auftrag).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(s.status == "laeuft" ? (s.stand.isEmpty ? "Arbeitet …" : s.stand) : (s.ergebnis ?? "Fertig."))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                    .contentTransition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
