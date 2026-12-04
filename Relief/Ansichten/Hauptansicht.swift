import SwiftUI

/// Die App ist eine Wand aus Putz: hinten die Wand (Metal), davor flach die Schrift, unten die Leiste.
struct Hauptansicht: View {
    @State private var wahl: Bereichswahl = Startwerte.bereich
    @State private var welt = Welt()
    @State private var ohr = Zuhoerer()
    @State private var lage = Wandlage()
    @State private var kurz: String? = nil             // Kurzbestätigung über der Leiste
    @State private var entwurf = ""                    // Text im Chatfeld
    @Environment(\.colorScheme) private var schema
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.everyMinute) { zeit in
            let minuten = Startwerte.minuten ?? Hauptansicht.minuten(zeit.date)
            VStack(spacing: 0) {
                Group {
                    if ohr.hoert || Startwerte.zuhoeren != nil {
                        ZuhoerenAnsicht(ohr: ohr, lage: lage)
                    } else {
                        switch wahl {
                        case .heute: HeuteAnsicht(welt: welt, lage: lage, minuten: minuten, datum: zeit.date) { wahl = $0 }
                        case .zuhause: ZuhauseAnsicht(welt: welt, lage: lage)
                        case .chat: ChatAnsicht(welt: welt, lage: lage, text: $entwurf)
                        case .auftraege: AuftraegeAnsicht(welt: welt, lage: lage)
                        case .projekte: ProjekteAnsicht(welt: welt, lage: lage)
                        }
                    }
                }
                .padding(.top, 6)
                // Wischen auf der Wand wechselt den Bereich. Ziehen auf einer Lampennische dimmt und zählt hier nicht.
                .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { g in
                    if abs(g.translation.width) > abs(g.translation.height) * 1.5 { lage.gewischt = Date() }
                }.onEnded { g in
                    let dx = g.translation.width, dy = g.translation.height
                    guard !ohr.hoert, abs(dx) > 70, abs(dx) > abs(dy) * 2.2, Date().timeIntervalSince(lage.gedimmt) > 0.5 else { return }
                    let alle = Bereichswahl.allCases
                    guard let i = alle.firstIndex(of: wahl) else { return }
                    let ziel = i + (dx < 0 ? 1 : -1)
                    guard alle.indices.contains(ziel) else { return }
                    wahl = alle[ziel]
                    Klopfen.reiter()
                })

                if let kurz, wahl != .chat, !ohr.hoert {
                    // Antwort, wenn man nicht im Chat ist: tippen führt hin
                    Button { wahl = .chat; self.kurz = nil } label: {
                        HStack(spacing: 8) {
                            NovaSatz(text: kurz)
                            Pfeil()
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 608)
                    .padding(.horizontal, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Leiste(wahl: $wahl, punktBeiAuftraegen: welt.wartetAufDich, hoert: ohr.hoert || Startwerte.zuhoeren != nil,
                       pegel: Startwerte.zuhoeren != nil ? 0.5 : ohr.pegel, sprechen: sprich, abbrechen: { ohr.beende(senden: false) },
                       imChat: wahl == .chat, kannSenden: !entwurf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       senden: { NotificationCenter.default.post(name: .novaSenden, object: nil) })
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
        .animation(.snappy(duration: 0.3), value: kurz)
        .onAppear {
            if let t = Startwerte.zuhoeren { ohr.text = t }
            welt.starte()
            Live.shared.raeumeAuf()
            Meldungen.shared.beiTipp = { aid in
                welt.gewaehlterAuftrag = aid
                wahl = .auftraege
                Task { await welt.frische() }
            }
            Meldungen.shared.beiAntwort = { Task { await welt.frische() } }
            UhrEmpfang.shared.eingabe = { text in await welt.eingabe(text, quelle: "uhr") }
            Meldungen.shared.starte()
        }
        .onChange(of: phase) { _, neu in
            if neu == .active { welt.starte(); Live.shared.raeumeAuf(); Meldungen.shared.melde(); Task { await welt.ladeKalender() } } else if neu == .background { welt.halte() }
        }
        .onChange(of: wahl) { _, _ in welt.gewaehlterAuftrag = wahl == .auftraege ? welt.gewaehlterAuftrag : nil }
        .onOpenURL { _ in wahl = .auftraege }
        .onChange(of: welt.projektRuf) { _, _ in wahl = .projekte }
        .onReceive(NotificationCenter.default.publisher(for: .novaSprechen)) { _ in if !ohr.hoert { sprich() } }
    }

    /// Sprechtaste: einmal tippen und drauflosreden; noch einmal tippen sendet sofort.
    private func sprich() {
        if ohr.hoert {
            ohr.beende(senden: true)
            return
        }
        Klopfen.an()
        kurz = nil
        ohr.starte { text in
            guard let text else { return }
            Klopfen.aus()
            Task {
                let antwort = await welt.eingabe(text)
                kurz = antwort
                try? await Task.sleep(for: .seconds(7))
                if kurz == antwort { kurz = nil }
            }
        }
    }

    static func minuten(_ d: Date) -> Int {
        let t = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (t.hour ?? 0) * 60 + (t.minute ?? 0)
    }
}

extension Notification.Name {
    static let novaSprechen = Notification.Name("nova.sprechen")
    static let novaSenden = Notification.Name("nova.senden")
}

/// Startwerte für Bildproben: `-ansicht zuhause -uhrzeit 09:10 -still 1 -beispiel 1 -zuhoeren "Licht im Wohnen aus"`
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
    static var zuhoeren: String? { UserDefaults.standard.string(forKey: "zuhoeren") }
}
