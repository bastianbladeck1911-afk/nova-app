import SwiftUI

enum Bereichswahl: String, CaseIterable, Identifiable {
    case heute, zuhause, chat, auftraege
    var id: String { rawValue }
    var name: String {
        switch self {
        case .heute: "Heute"
        case .zuhause: "Zuhause"
        case .chat: "Chat"
        case .auftraege: "Aufträge"
        }
    }
    var zeichen: String {
        switch self {
        case .heute: "sun.max"
        case .zuhause: "house"
        case .chat: "bubble.left"
        case .auftraege: "checklist"
        }
    }
}

/// Leiste: vier Reiter in einer Mulde, das weiße Licht steht beim gewählten; daneben die Sprechtaste im orangen Licht.
struct Leiste: View {
    @Binding var wahl: Bereichswahl
    var punktBeiAuftraegen: Bool
    var sprechen: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 2) {
                ForEach(Bereichswahl.allCases) { b in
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
                        .background { if wahl == b { Color.clear.wandLicht(.reiter) } }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(b.name)
                    .accessibilityAddTraits(wahl == b ? .isSelected : [])
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .nische(radius: 31)

            Button(action: sprechen) {
                Image(systemName: "mic")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .nische(radius: 31, licht: .sprechtaste)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sprechen")
        }
    }
}
