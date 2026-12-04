import SwiftUI

enum Bereichswahl: String, CaseIterable, Identifiable {
    case heute, zuhause, chat, auftraege, projekte
    var id: String { rawValue }
    var name: String {
        switch self {
        case .heute: "Heute"
        case .zuhause: "Zuhause"
        case .chat: "Chat"
        case .auftraege: "Aufträge"
        case .projekte: "Projekte"
        }
    }
    var zeichen: String {
        switch self {
        case .heute: "sun.max"
        case .zuhause: "house"
        case .chat: "bubble.left"
        case .auftraege: "checklist"
        case .projekte: "square.grid.2x2"
        }
    }
}

/// Leiste: aus der Wand geprägt wie die große Uhrzeit. Der gewählte Reiter ist in die Platte gedrückt und steht im weißen Licht;
/// daneben, in Ruhe ebenfalls erhaben, die Sprechtaste im orangen Licht.
/// Beim Zuhören bleibt nur „Abbrechen“, die Sprechtaste wird zur eingedrückten Fertig-Taste.
struct Leiste: View {
    @Binding var wahl: Bereichswahl
    var punktBeiAuftraegen: Bool
    var hoert: Bool
    var pegel: Float
    var sprechen: () -> Void
    var abbrechen: () -> Void
    var imChat = false                  // im Chat ist die runde Taste „Senden“
    var kannSenden = false
    var senden: () -> Void = {}

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 2) {
                if hoert {
                    Button(action: abbrechen) {
                        Text("Abbrechen").font(.system(size: 16, weight: .bold)).foregroundStyle(Farbe.tinte)
                            .padding(.horizontal, 24).frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                } else {
                    ForEach(Bereichswahl.allCases) { b in reiter(b) }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .platte(radius: 31)

            // Kurz tippen: im Chat senden, sonst sprechen. Gedrückt halten spricht auch im Chat.
            runde
                .onTapGesture { if hoert || !imChat { sprechen() } else { senden() } }
                .onLongPressGesture(minimumDuration: 0.35) { sprechen() }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(hoert ? "Fertig, senden" : imChat ? "Senden" : "Sprechen")
                .accessibilityAction { if hoert || !imChat { sprechen() } else { senden() } }
                .accessibilityAction(named: "Sprechen") { sprechen() }
        }
    }

    private var runde: some View {
        Group {
            if hoert {
                RoundedRectangle(cornerRadius: 5).fill(.white).frame(width: 18, height: 18)
            } else {
                Image(systemName: imChat ? "arrow.up" : "mic")
                    .font(.system(size: 23, weight: imChat ? .bold : .semibold))
                    .foregroundStyle(.white.opacity(imChat && !kannSenden ? 0.55 : 1))
            }
        }
        // In Ruhe erhaben mit Rand; während der Aufnahme füllt die Mulde die ganze Taste: eingedrückt
        .frame(width: hoert ? 62 : 52, height: hoert ? 62 : 52)
        .nische(radius: hoert ? 31 : 26, licht: .sprechtaste(pegel: pegel, hoert: hoert))
        .frame(width: 62, height: 62)
        .platte(radius: 31)
        .contentShape(Circle())
    }

    private func reiter(_ b: Bereichswahl) -> some View {
        Button {
            guard wahl != b else { return }
            wahl = b
            Klopfen.reiter()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: b.zeichen).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                Text(b.name).font(.system(size: 10.5, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(wahl == b ? Farbe.tinte : Farbe.tinte2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if b == .auftraege && punktBeiAuftraegen {
                    Circle().fill(Farbe.akzent).frame(width: 8, height: 8).offset(x: 13, y: 5)
                }
            }
            .background { if wahl == b { Color.clear.nische(tiefe: -0.45, radius: 25, licht: .reiter) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(b.name)
        .accessibilityAddTraits(wahl == b ? .isSelected : [])
    }
}
