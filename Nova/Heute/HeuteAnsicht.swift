// Heute: Gruß, Wetter, was gerade zählt, dein Tag und deine Erinnerungen – auf dem lebendigen Himmel.
import SwiftUI
import EventKit

struct HeuteAnsicht: View {
    @Environment(NovaStand.self) private var stand
    @State private var einstellungen = false
    @State private var meldung: Meldung?
    @State private var terminBearbeiten: TerminZiel?
    @State private var erinnerung: Erinnerung?
    @State private var wetterBlatt = false
    @State private var neu = ""
    @State private var erledigt = 0
    @State private var abgehakt: Set<String> = []
    @Environment(\.openURL) private var oeffne
    @FocusState private var tippt: Bool
    @Environment(\.horizontalSizeClass) private var breite

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    wetter
                    zusammenfassung
                    if !stand.verbunden { offline }
                    if breite == .regular {                      // iPad: zwei Spalten statt einer langen
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 8) { wichtig; erinnerungen }
                            VStack(alignment: .leading, spacing: 8) { deinTag }
                        }
                    } else {
                        wichtig
                        deinTag
                        erinnerungen
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .wischWechsel(links: .zuhause)
            .defaultScrollAnchor(Zeit.demo && ProcessInfo.processInfo.arguments.contains("-Unten") ? .bottom : .top)
            .refreshable { await stand.aktualisiere() }
            .background { Himmel(lage: stand.start.wetter?.lage) }
            .navigationTitle(gruss())
            .navigationSubtitle("Basti · " + Zeit.jetzt().formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { withAnimation(.smooth(duration: 0.35)) { stand.aktivitaetOffen = true } } label: {
                        Image(systemName: stand.laeuftEtwas ? "sparkles" : "list.bullet.below.rectangle")
                            .symbolEffect(.pulse, isActive: stand.laeuftEtwas)
                    }
                    .badge(stand.offeneAktivitaet)
                    .accessibilityLabel("Aktivität")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { einstellungen = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Einstellungen")
                }
            }
            .sheet(isPresented: $einstellungen) { EinstellungenAnsicht() }
            .sheet(item: $meldung) { m in MeldungBlatt(meldung: m, bearbeite: { terminBearbeiten = TerminZiel(termin: $0) }) }
            .sheet(item: $erinnerung) { e in ErinnerungBlatt(erinnerung: e) }
            .sheet(isPresented: $wetterBlatt) { WetterBlatt() }
            .sheet(item: $terminBearbeiten) { z in TerminEditor(termin: z.termin) { terminBearbeiten = nil; Task { await stand.ladeKalender() } }.ignoresSafeArea() }
            .sensoryFeedback(.success, trigger: erledigt)
            .onAppear { if Zeit.demo && ProcessInfo.processInfo.arguments.contains("-Einstellungen") { einstellungen = true } }
        }
        .foregroundStyle(.white)
    }

    // MARK: Wetter
    @ViewBuilder private var wetter: some View {
        if let w = stand.start.wetter {
            Button { wetterBlatt = true } label: {
                HStack(alignment: .center, spacing: 14) {
                    Text("\(w.jetzt)°").font(.system(size: 64, weight: .thin, design: .rounded)).contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 3) {
                        Label(w.lage.prefix(1).uppercased() + w.lage.dropFirst(), systemImage: wetterSymbol(w.lage))
                            .font(.headline).symbolRenderingMode(.multicolor)
                        Text("\(w.min)° bis \(w.max)° · \(w.regen >= 60 ? "Regen wahrscheinlich" : w.regen >= 30 ? "vielleicht Regen" : "bleibt trocken")")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer(minLength: 0)
                    Label(w.ort, systemImage: "location.fill").font(.footnote).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
        }
    }

    /// Ein Satz über den Tag, wie ein Assistent ihn sagen würde.
    @ViewBuilder private var zusammenfassung: some View {
        let jetzt = Zeit.jetzt()
        let heute = stand.termine.filter { Calendar.current.isDate($0.start, inSameDayAs: jetzt) && $0.schluss > jetzt }
        let faellig = stand.erinnerungen.filter { e in e.datum.map { Calendar.current.isDateInToday($0) || $0 < jetzt } ?? false }.count
        let teile: [String] = [
            heute.isEmpty ? "Heute keine Termine mehr" : heute.count == 1 ? "Noch 1 Termin" : "Noch \(heute.count) Termine",
            heute.first.map { "als Nächstes \($0.titel) um \(Zeit.uhr($0.start))" },
            faellig > 0 ? (faellig == 1 ? "1 Erinnerung fällig" : "\(faellig) Erinnerungen fällig") : nil,
        ].compactMap { $0 }
        Text(teile.joined(separator: " · "))
            .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 4).padding(.top, 2)
            .contentTransition(.opacity)
            .animation(.smooth, value: teile)
    }

    private var offline: some View {
        Label("Nova ist gerade nicht erreichbar – du siehst den letzten Stand.", systemImage: "wifi.slash")
            .font(.footnote).foregroundStyle(.white.opacity(0.8))
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(.orange.opacity(0.25)), in: .rect(cornerRadius: 16))
            .padding(.top, 6)
    }

    // MARK: Gerade wichtig
    private var wichtig: some View {
        VStack(alignment: .leading, spacing: 8) {
            Abschnitt("Gerade wichtig")
            GlasGruppe {
                let m = stand.meldungen
                if m.isEmpty {
                    Zeile {
                        Kachel(symbol: "checkmark.seal.fill", farbe: .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Alles ruhig").font(.body.weight(.semibold))
                            Text("Nichts wartet auf dich.").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                ForEach(Array(m.enumerated()), id: \.element.id) { i, x in
                    Button { meldung = x } label: {
                        Zeile(trenner: i > 0) {
                            Kachel(symbol: x.symbol, farbe: x.farbe)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.titel).font(.body.weight(.semibold)).lineLimit(1)
                                Text(x.text).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Pfeil()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Dein Tag
    private var kommende: [Termin] {
        let jetzt = Zeit.jetzt()
        return stand.termine.filter { $0.schluss > jetzt }.sorted { $0.start < $1.start }.prefix(6).map { $0 }
    }

    private var deinTag: some View {
        VStack(alignment: .leading, spacing: 8) {
            Abschnitt(titel: "Dein Tag") {
                if stand.darfKalender {
                    Button { terminBearbeiten = TerminZiel(termin: nil) } label: { Image(systemName: "plus").font(.body.weight(.semibold)) }
                        .buttonStyle(.glass).accessibilityLabel("Neuer Termin")
                }
            }
            GlasGruppe {
                Zeitleiste(termine: stand.termine)
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
                if kommende.isEmpty {
                    Zeile(trenner: true) { Text("Keine Termine in den nächsten Tagen.").foregroundStyle(.white.opacity(0.7)) }
                }
                ForEach(kommende) { t in
                    Button { if stand.darfKalender { terminBearbeiten = TerminZiel(termin: t) } } label: {
                        Zeile(trenner: true) {
                            Capsule().fill(Kalenderfarbe.fuer(t)).frame(width: 4, height: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.titel).lineLimit(1)
                                if let o = t.ort, !o.isEmpty { Text(o).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(tagText(t)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                if !t.istGanztags { Text(Zeit.uhr(t.schluss)).font(.footnote).foregroundStyle(.white.opacity(0.55)).monospacedDigit() }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if stand.darfKalender { Button { terminBearbeiten = TerminZiel(termin: t) } label: { Label("Bearbeiten", systemImage: "pencil") } }
                        if let o = t.ort, !o.isEmpty, let u = URL(string: "maps://?daddr=" + (o.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")) {
                            Button { oeffne(u) } label: { Label("Route in Karten", systemImage: "car.fill") }
                        }
                        Button { UIPasteboard.general.string = "\(t.titel), \(tagText(t))" } label: { Label("Kopieren", systemImage: "doc.on.doc") }
                    }
                }
            }
        }
    }

    private func tagText(_ t: Termin) -> String {
        let k = Calendar.current
        let tag = k.isDate(t.start, inSameDayAs: Zeit.jetzt()) ? "" :
            k.isDateInTomorrow(t.start) ? "morgen " : t.start.formatted(.dateTime.weekday(.abbreviated)) + " "
        return t.istGanztags ? (tag.isEmpty ? "ganztags" : tag.trimmingCharacters(in: .whitespaces)) : tag + Zeit.uhr(t.start)
    }

    // MARK: Erinnerungen
    private var erinnerungen: some View {
        VStack(alignment: .leading, spacing: 8) {
            Abschnitt("Erinnerungen")
            GlasGruppe {
                ForEach(Array(stand.erinnerungen.prefix(6).enumerated()), id: \.element.id) { i, e in
                    Zeile(trenner: i > 0) {
                        Button { hake(e) } label: {
                            Image(systemName: abgehakt.contains(e.id) ? "checkmark.circle.fill" : "circle").font(.title2)
                                .foregroundStyle(abgehakt.contains(e.id) ? Color.green : e.ueberfaellig ? Color.orange : .white.opacity(0.55))
                                .contentTransition(.symbolEffect(.replace))
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(e.titel) abhaken")
                        Button { erinnerung = e } label: {
                            HStack {
                                Text(e.titel).lineLimit(2)
                                Spacer()
                                if let d = e.datum {
                                    Text(faelligText(d)).font(.subheadline)
                                        .foregroundStyle(e.ueberfaellig ? Color.orange : .white.opacity(0.55))
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .contextMenu {
                        Button { hake(e) } label: { Label("Erledigt", systemImage: "checkmark.circle") }
                        Button { erinnerung = e } label: { Label("Bearbeiten", systemImage: "pencil") }
                        Button(role: .destructive) { stand.loesche(e) } label: { Label("Löschen", systemImage: "trash") }
                    }
                    .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
                }
                Zeile(trenner: !stand.erinnerungen.isEmpty) {
                    Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.white.opacity(0.85))
                    TextField("Neue Erinnerung", text: $neu)
                        .focused($tippt).submitLabel(.done)
                        .onSubmit { stand.neueErinnerung(neu); neu = "" }
                }
            }
        }
    }

    /// Abhaken mit kurzem Häkchen, dann gleitet die Erinnerung weg (wie in Apples Erinnerungen)
    private func hake(_ e: Erinnerung) {
        erledigt += 1
        withAnimation(.smooth(duration: 0.25)) { _ = abgehakt.insert(e.id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { stand.erledige(e); abgehakt.remove(e.id) }
    }

    private func faelligText(_ d: Date) -> String {
        let k = Calendar.current
        if k.isDateInToday(d) { return "heute" }
        if k.isDateInTomorrow(d) { return "morgen" }
        if k.isDateInYesterday(d) { return "seit gestern" }
        if d < Zeit.jetzt() { return "seit " + d.formatted(.dateTime.day().month(.abbreviated)) }
        if let tage = k.dateComponents([.day], from: Zeit.jetzt(), to: d).day, tage < 7 { return d.formatted(.dateTime.weekday(.wide)) }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }
}

struct TerminZiel: Identifiable { let id = UUID(); let termin: Termin? }

/// Gleiche Farbe je Kalender, damit man Familie, Arbeit usw. sofort unterscheidet.
enum Kalenderfarbe {
    static let palette: [Color] = [.orange, .teal, .green, .purple, .pink, .indigo, .yellow, .mint]
    static func fuer(_ t: Termin) -> Color {
        let n = (t.kalender ?? "").unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return palette[n % palette.count]
    }
}

/// Der Tag als Stundenleiste: Termine als Blöcke, „Jetzt“ als leuchtender Strich. Scrollt von selbst zur aktuellen Stunde.
struct Zeitleiste: View {
    /// Solange die Zeitleiste waagerecht gezogen wird, wechselt Wischen nicht den Bereich.
    nonisolated(unsafe) static var wirdGezogen = false
    let termine: [Termin]
    private let breite: CGFloat = 64
    private let von = 6, bis = 24

    private var heute: [Termin] {
        termine.filter { !$0.istGanztags && Calendar.current.isDate($0.start, inSameDayAs: Zeit.jetzt()) }
    }
    private func x(_ d: Date) -> CGFloat {
        let k = Calendar.current
        let h = Double(k.component(.hour, from: d)) + Double(k.component(.minute, from: d)) / 60
        return CGFloat(h - Double(von)) * breite
    }

    var body: some View {
        ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(von..<bis, id: \.self) { h in
                        VStack(alignment: .leading) {
                            Text("\(h)").font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.55))
                            Spacer()
                        }
                        .frame(width: breite, height: 92, alignment: .leading)
                        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.top, 16) }
                        .id(h)
                    }
                }
                ForEach(heute) { t in
                    let farbe = Kalenderfarbe.fuer(t)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Zeit.uhr(t.start)).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(farbe)
                        Text(t.titel).font(.caption.weight(.semibold)).lineLimit(2)
                    }
                    .padding(8)
                    .frame(width: max(x(t.schluss) - x(t.start) - 4, 96), height: 60, alignment: .topLeading)
                    .background(farbe.opacity(0.22), in: .rect(cornerRadius: 12))
                    .overlay(alignment: .leading) { Capsule().fill(farbe).frame(width: 3).padding(.vertical, 8) }
                    .offset(x: x(t.start), y: 24)
                }
                Capsule().fill(.white).frame(width: 2, height: 76)
                    .shadow(color: .white.opacity(0.8), radius: 6)
                    .offset(x: x(Zeit.jetzt()), y: 16)
            }
            .frame(width: CGFloat(bis - von) * breite, height: 92, alignment: .topLeading)
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            if phase != .idle { Zeitleiste.wirdGezogen = true }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Zeitleiste.wirdGezogen = false } }
        }
        .defaultScrollAnchor(UnitPoint(x: max(0, min(1, (x(Zeit.jetzt()) - breite) / (CGFloat(bis - von) * breite - 300))), y: 0))
    }
}
