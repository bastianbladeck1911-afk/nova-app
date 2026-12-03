import SwiftUI

/// Die App ist eine Wand aus Putz: hinten die Wand (Metal), davor flach die Schrift, unten die Leiste.
struct Hauptansicht: View {
    @State private var wahl: Bereichswahl = Startwerte.bereich
    @State private var welt = Beispielwelt()
    @State private var lage = Wandlage()
    @State private var hinweis = false
    @Environment(\.colorScheme) private var schema
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        TimelineView(.everyMinute) { zeit in
            let minuten = Startwerte.minuten ?? Hauptansicht.minuten(zeit.date)
            VStack(spacing: 0) {
                Group {
                    switch wahl {
                    case .heute: HeuteAnsicht(welt: welt, lage: lage, minuten: minuten, datum: zeit.date) { wahl = $0 }
                    case .zuhause: ZuhauseAnsicht(welt: welt, lage: lage)
                    case .chat: ChatAnsicht(lage: lage)
                    case .auftraege: AuftraegeAnsicht(welt: welt, lage: lage)
                    }
                }
                .padding(.top, 6)

                Leiste(wahl: $wahl, punktBeiAuftraegen: welt.wartetAufDich) { hinweis = true }
                    .frame(maxWidth: 608)
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
            }
            .backgroundPreferenceValue(WandMeldungKey.self) { meldung in
                GeometryReader { g in
                    WandMetall(szene: WandSzene(groesse: g.size, ursprung: g.frame(in: .global).origin, meldung: meldung,
                                                dunkel: schema == .dark, minuten: minuten, ruhig: ruhig || Startwerte.still),
                               lage: lage)
                }
                .ignoresSafeArea()
            }
        }
        .background(Farbe.wand.ignoresSafeArea())
        .alert("Sprechen folgt in Etappe 1", isPresented: $hinweis) {
            Button("Gut", role: .cancel) {}
        } message: {
            Text("Die Sprechtaste ist schon da. Zuhören und Verstehen baue ich als Nächstes ein.")
        }
    }

    static func minuten(_ d: Date) -> Int {
        let t = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (t.hour ?? 0) * 60 + (t.minute ?? 0)
    }
}

/// Startwerte für Bildproben: `-ansicht zuhause -uhrzeit 09:10 -still 1`
enum Startwerte {
    static var bereich: Bereichswahl {
        Bereichswahl(rawValue: UserDefaults.standard.string(forKey: "ansicht") ?? "") ?? .heute
    }
    static var minuten: Int? {
        guard let t = UserDefaults.standard.string(forKey: "uhrzeit") else { return nil }
        let teile = t.split(separator: ":").compactMap { Int($0) }
        return teile.count == 2 ? teile[0] * 60 + teile[1] : nil
    }
    static var still: Bool { UserDefaults.standard.bool(forKey: "still") }
}
