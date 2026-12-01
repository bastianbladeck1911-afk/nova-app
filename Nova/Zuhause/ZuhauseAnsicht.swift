// Zuhause im Design von Apple Home – mit deinen Geräten aus Home Assistant.
// Je Raum: Szenen als Knöpfe, darunter Kacheln. Was an ist, leuchtet. Antippen schaltet, lange drücken öffnet Details.
import SwiftUI

struct ZuhauseAnsicht: View {
    @StateObject private var haus = Haus.shared
    @State private var detail: HausGeraet?
    @State private var getippt = 0
    @State private var tuerEinrichten = false
    @State private var langGedrueckt = Date.distantPast
    @State private var lang = 0
    private let spalten = [GridItem(.adaptive(minimum: 160), spacing: 10)]      // iPhone 2, iPad 4–6 Spalten

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let f = haus.fehler, haus.daten == nil {
                        ContentUnavailableView("Zuhause nicht erreichbar", systemImage: "house.slash", description: Text(f)).padding(.top, 60)
                    } else if let d = haus.daten {
                        ueberblick(d).padding(.top, 2)
                        if let t = d.tuer { HaustuerKarte(tuer: t, haus: haus, einrichten: { tuerEinrichten = true }).padding(.top, 4) }
                        let allgemein = d.szenen.filter { $0.raum.isEmpty }
                        if !allgemein.isEmpty { szenenLeiste(allgemein).padding(.top, 2) }
                        ForEach(d.raeume) { r in raum(r, szenen: d.szenen.filter { $0.raum == r.name }) }
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .wischWechsel(links: .projekte, rechts: .heute)
            .background { ProjektGrund() }
            .navigationTitle("Zuhause")
            .refreshable { await haus.lade() }
            .sheet(item: $detail) { g in GeraetBlatt(geraetID: g.id) }
            .sensoryFeedback(.impact(weight: .light), trigger: getippt)
            .sensoryFeedback(.success, trigger: haus.tuerOffen)
            .sheet(isPresented: $tuerEinrichten) { TuerEinrichtenBlatt(haus: haus) }
            .task {                                           // solange sichtbar: alle 1,5 Sekunden (Server hält Home Assistant live)
                while !Task.isCancelled { await haus.lade(); try? await Task.sleep(nanoseconds: 1_500_000_000) }
            }
            .overlay(alignment: .bottom) {
                if let f = haus.fehler, haus.daten != nil {
                    Text(f).font(.footnote).padding(10).glassEffect(.regular.tint(.orange.opacity(0.3)), in: .capsule).padding(.bottom, 90)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func raum(_ r: HausRaum, szenen: [HausSzene]) -> some View {
        let raumlicht = r.geraete.first { $0.istRaumlicht }
        let rest = r.geraete.filter { !$0.istRaumlicht }
        let nurRaumlicht = !rest.contains { $0.art == "light" }       // z. B. Küche, Essen: die Raumlampe ist die Kachel
        let einzeln = nurRaumlicht ? r.geraete : rest
        let gruppe = nurRaumlicht ? nil : raumlicht
        let an = einzeln.filter { $0.art == "light" && $0.an }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(r.name).font(.title3.weight(.semibold))
                        if let t = r.temperatur {
                            Label(t, systemImage: "thermometer.medium").font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75)).contentTransition(.numericText())
                        }
                    }
                    if an > 0 { Text(an == 1 ? "1 Licht an" : "\(an) Lichter an").font(.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer()
                if let g = gruppe, g.schaltbar {                // ganzer Raum an/aus – wie in Apple Home
                    Button { getippt += 1; haus.schalte(g) } label: {
                        Image(systemName: g.an ? "lightbulb.fill" : "lightbulb")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(g.an ? Color.yellow : .white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(g.an ? Color.white.opacity(0.9) : .white.opacity(0.14)))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(g.an ? "\(r.name): alle Lichter aus" : "\(r.name): alle Lichter an")
                }
            }
            .padding(.horizontal, 4).padding(.top, 18)
            if !szenen.isEmpty { szenenLeiste(szenen) }
            LazyVGrid(columns: spalten, spacing: 10) {
                ForEach(einzeln) { g in kachel(g).einschweben() }
            }
        }
    }

    /// Zählt, was als Kachel leuchtet: einzelne Lampen, eigene Gruppen und Raumlampen ohne Einzellampen (Küche, Essen).
    static func lichterAn(_ d: HausDaten) -> Int {
        var n = 0
        for r in d.raeume {
            let nurRaumlicht: Bool = !r.geraete.contains { $0.art == "light" && !$0.istRaumlicht }
            for g in r.geraete where g.art == "light" && g.an && r.name != "Weitere Geräte" {
                if g.istRaumlicht { if nurRaumlicht { n += 1 } } else { n += 1 }
            }
        }
        return n
    }

    /// Auf einen Blick wie in Apple Home: wie viele Lichter an sind (tippen = alles aus), Temperaturen.
    private func ueberblick(_ d: HausDaten) -> some View {
        let anzahl: Int = Self.lichterAn(d)
        let wohnung = d.raeume.first { $0.name == "Weitere Geräte" }?.geraete.first { $0.art == "light" && $0.gruppe }
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if let w = wohnung, anzahl > 0 {
                    Button { getippt += 1; haus.schalte(w, aktion: "aus") } label: {
                        Label(anzahl == 1 ? "1 Licht an · alles aus" : "\(anzahl) Lichter an · alles aus", systemImage: "lightbulb.fill")
                    }
                    .buttonStyle(UeberblickChip(farbe: .yellow))
                } else {
                    Label("Alle Lichter aus", systemImage: "lightbulb.slash").modifier(UeberblickChipText(farbe: .white))
                }
                ForEach(d.raeume.filter { $0.temperatur != nil }) { r in
                    Label("\(r.name) \(r.temperatur ?? "")", systemImage: "thermometer.medium").modifier(UeberblickChipText(farbe: .orange))
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
        .contentTransition(.numericText())
        .animation(.smooth, value: anzahl)
    }

    private func szenenLeiste(_ s: [HausSzene]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(s) { x in
                    Button { getippt += 1; haus.szene(x) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(.yellow)
                            Text(x.name).font(.footnote.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in                  // beim Scrollen der Szenen nie die Seite wechseln
            if phase != .idle { Zeitleiste.wirdGezogen = true }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Zeitleiste.wirdGezogen = false } }
        }
    }

    /// Kompakte Kachel wie in Apple Home: Symbol links, Name und Zustand rechts. An = hell.
    private func kachel(_ g: HausGeraet) -> some View {
        let hell = g.leuchtet
        return Button {
            if Date().timeIntervalSince(langGedrueckt) < 0.8 { return }           // langes Drücken hat schon das Detail geöffnet
            if g.schaltbar { getippt += 1; haus.schalte(g) } else { detail = g }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: g.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(hell ? g.lichtfarbe : .white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(hell ? g.lichtfarbe.opacity(0.25) : .white.opacity(0.12)))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: g.an)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(g.zustandText).font(.caption).lineLimit(1)
                        .foregroundStyle(hell ? Color.black.opacity(0.55) : .white.opacity(0.6))
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if g.gesperrt { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.white.opacity(0.6)) }
            }
            .foregroundStyle(hell ? Color.black : .white)
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background { if hell { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.93)) } }
            .glassEffect(hell ? .identity : .regular.interactive(), in: .rect(cornerRadius: 18))
            .opacity(g.erreichbar ? 1 : 0.5)
        }
        .buttonStyle(KachelDruck())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.38).onEnded { _ in
            langGedrueckt = Date(); lang += 1; detail = g                   // lange drücken = Details (wie in Apple Home)
        })
        .sensoryFeedback(.impact(weight: .medium), trigger: lang)
        .accessibilityLabel("\(g.name), \(g.zustandText)")
        .accessibilityAction(named: "Details") { detail = g }
    }
}

struct UeberblickChip: ButtonStyle {
    var farbe: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label.modifier(UeberblickChipText(farbe: farbe)).scaleEffect(c.isPressed ? 0.95 : 1).animation(.spring(response: 0.25), value: c.isPressed)
    }
}
struct UeberblickChipText: ViewModifier {
    var farbe: Color
    func body(content: Content) -> some View {
        content.font(.footnote.weight(.semibold)).symbolRenderingMode(.hierarchical)
            .labelStyle(ChipLabel(farbe: farbe))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
    }
}
struct ChipLabel: LabelStyle {
    var farbe: Color
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 6) { c.icon.foregroundStyle(farbe); c.title }
    }
}

/// Kachel gibt beim Drücken leicht nach (wie Apple Home).
struct KachelDruck: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.96 : 1).animation(.spring(response: 0.25, dampingFraction: 0.7), value: c.isPressed)
    }
}

/// Details eines Geräts: großer Helligkeitsregler, Farben und Weißtöne – Änderungen gehen schon während des Ziehens raus.
struct GeraetBlatt: View {
    let geraetID: String
    @ObservedObject private var haus = Haus.shared
    @Environment(\.dismiss) private var zu
    @State private var hell: Double = 50
    @State private var kelvin: Double = 3000
    @State private var zuletztGesendet = Date.distantPast
    @State private var eigeneFarbe: Color = .orange

    private var g: HausGeraet? { haus.daten?.raeume.flatMap(\.geraete).first { $0.id == geraetID } }
    private var hintergrund: Color {
        guard let g, g.leuchtet else { return .clear }
        return g.lichtfarbe.opacity(0.18)
    }
    private static let farben: [(String, Double, Double)] = [("Rot", 0, 100), ("Orange", 28, 100), ("Gelb", 50, 90), ("Grün", 120, 80),
                                                             ("Türkis", 175, 80), ("Blau", 225, 90), ("Lila", 275, 85), ("Rosa", 320, 70)]
    private static let weiss: [(String, Int)] = [("Kerze", 2200), ("Warm", 2700), ("Neutral", 4000), ("Tageslicht", 6000)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if let g {
                    VStack(spacing: 26) {
                        kopf(g)
                        if g.schaltbar && g.art == "light" {
                            regler(g)
                            if g.licht?.weiss == true { weisstoene(g) }
                            if g.licht?.farbe == true { farbwahl(g) }
                        } else if g.schaltbar {
                            Toggle("Eingeschaltet", isOn: Binding(get: { g.an }, set: { _ in haus.schalte(g) })).padding().glassEffect(.regular, in: .rect(cornerRadius: 20))
                        } else if g.gesperrt {
                            Label("Gesperrt – hängt am Nova-Server und wird nie geschaltet.", systemImage: "lock.fill")
                        }
                    }
                    .padding(20)
                }
            }
            .background { hintergrund.ignoresSafeArea().animation(.smooth, value: hintergrund) }
            .navigationTitle(g?.name ?? "Gerät").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .presentationDetents([.large])
        .presentationBackground(.thinMaterial)
        .onAppear {
            hell = Double(g?.helligkeit ?? 50)
            kelvin = Double(g?.licht?.kelvin ?? 3000)
        }
    }

    private func kopf(_ g: HausGeraet) -> some View {
        VStack(spacing: 6) {
            Image(systemName: g.symbol).font(.system(size: 44, weight: .semibold))
                .foregroundStyle(g.leuchtet ? g.lichtfarbe : .secondary)
                .symbolEffect(.bounce, value: g.an)
                .contentTransition(.symbolEffect(.replace))
            Text(g.zustandText).font(.title3.weight(.semibold)).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .onTapGesture { if g.schaltbar { haus.schalte(g) } }
    }

    /// Großer senkrechter Regler wie in Apple Home: ziehen = Helligkeit, tippen oben/unten = an/aus.
    private func regler(_ g: HausGeraet) -> some View {
        GeometryReader { geo in
            let h = geo.size.height
            let anteil = g.an ? hell / 100 : 0
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.white.opacity(0.12))
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(g.lichtfarbe.gradient)
                    .frame(height: max(0, h * anteil))
                    .animation(.interactiveSpring(response: 0.25), value: anteil)
            }
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .overlay(alignment: .bottom) {
                Image(systemName: g.an ? "lightbulb.fill" : "lightbulb").font(.title2).foregroundStyle(g.an ? .black.opacity(0.6) : .white.opacity(0.7)).padding(.bottom, 22)
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let anteilNeu: Double = Double(1 - v.location.y / h)
                hell = max(1, min(100, anteilNeu * 100))
                if Date().timeIntervalSince(zuletztGesendet) > 0.2 {           // während des Ziehens 5× pro Sekunde senden
                    zuletztGesendet = Date(); haus.schalte(g, aktion: "helligkeit", wert: Int(hell))
                }
            }.onEnded { _ in haus.schalte(g, aktion: "helligkeit", wert: Int(hell)) })
            .sensoryFeedback(.selection, trigger: Int(hell) / 10)
        }
        .frame(width: 130, height: 300)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Helligkeit")
        .accessibilityValue("\(Int(hell)) Prozent")
        .accessibilityAdjustableAction { r in
            hell = max(1, min(100, hell + (r == .increment ? 10 : -10))); haus.schalte(g, aktion: "helligkeit", wert: Int(hell))
        }
    }

    private func weissKreis(_ g: HausGeraet, name: String, k: Int) -> some View {
        let aktiv: Bool = g.licht?.hs == nil && abs((g.licht?.kelvin ?? 0) - k) < 250
        let rand: CGFloat = aktiv ? 3 : 0
        return Button { kelvin = Double(k); haus.schalte(g, aktion: "farbtemperatur", wert: k) } label: {
            VStack(spacing: 6) {
                Circle().fill(LichtDaten.farbe(kelvin: k)).frame(width: 46, height: 46).overlay(Circle().strokeBorder(.white, lineWidth: rand))
                Text(name).font(.caption2)
            }
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity)
    }

    private func weisstoene(_ g: HausGeraet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Weißtöne").font(.headline)
            HStack(spacing: 14) {
                ForEach(Self.weiss, id: \.1) { w in weissKreis(g, name: w.0, k: w.1) }
            }
            Slider(value: $kelvin, in: Double(g.licht?.kmin ?? 2200)...Double(g.licht?.kmax ?? 6500), step: 100) { e in
                if !e { haus.schalte(g, aktion: "farbtemperatur", wert: Int(kelvin)) }
            }
            .tint(LichtDaten.farbe(kelvin: Int(kelvin)))
        }
        .padding(16).glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func istAktiv(_ g: HausGeraet, h: Double) -> Bool {
        guard let hs = g.licht?.hs, hs.count == 2 else { return false }
        return abs(hs[0] - h) < 12 && hs[1] > 30
    }

    private func farbKreis(_ g: HausGeraet, name: String, h: Double, sat: Double) -> some View {
        let farbe = Color(hue: h / 360, saturation: sat / 100, brightness: 1)
        let rand: CGFloat = istAktiv(g, h: h) ? 3 : 0
        let werte: [Double] = [h, sat]
        return Button { haus.schalte(g, aktion: "farbe", wert: werte) } label: {
            Circle().fill(farbe).frame(width: 46, height: 46).overlay(Circle().strokeBorder(.white, lineWidth: rand))
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func farbwahl(_ g: HausGeraet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Farben").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
                ForEach(Self.farben, id: \.0) { f in farbKreis(g, name: f.0, h: f.1, sat: f.2) }
            }
            ColorPicker("Eigene Farbe", selection: $eigeneFarbe, supportsOpacity: false)
                .onChange(of: eigeneFarbe) { _, f in
                    var hu: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
                    UIColor(f).getHue(&hu, saturation: &sa, brightness: &br, alpha: &al)
                    haus.schalte(g, aktion: "farbe", wert: [Double(hu * 360), Double(sa * 100)])
                }
        }
        .padding(16).glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

/// Haustür (Ring Intercom): letztes Klingeln, Akku, „Tür öffnen“ mit Face ID.
struct HaustuerKarte: View {
    let tuer: HausTuer
    @ObservedObject var haus: Haus
    var einrichten: () -> Void
    @State private var oeffnet = false

    private var zuletzt: String {
        guard let z = tuer.zuletzt, let d = Zeit.lies(z) else { return "Noch nicht geklingelt" }
        return "Geklingelt " + Zeit.relativ(d)
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "door.left.hand.closed").font(.title2).foregroundStyle(.white)
                .frame(width: 46, height: 46).background(Circle().fill(.white.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(tuer.name).font(.headline)
                Text(haus.tuerMeldung ?? zuletzt).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                if let b = tuer.batterie { Label("\(b) %", systemImage: "battery.75percent").font(.caption2).foregroundStyle(.white.opacity(0.5)) }
            }
            Spacer()
            if tuer.oeffnen {
                if tuer.eingerichtet && TuerSchluessel.vorhanden {
                    Button {
                        oeffnet = true
                        Task { await haus.oeffneTuer(); oeffnet = false }
                    } label: {
                        Label(oeffnet ? "…" : "Öffnen", systemImage: "faceid").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Capsule().fill(Color(red: 0.04, green: 0.47, blue: 1)))
                    }
                    .buttonStyle(.plain).disabled(oeffnet)
                    .accessibilityLabel("Haustür öffnen mit Face ID")
                } else {
                    Button("Einrichten", action: einrichten).font(.subheadline.weight(.semibold)).buttonStyle(.glass)
                }
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

/// Einmalige Einrichtung: Schlüssel im Sicherheitschip erzeugen, Prüfcode zeigen, Basti gibt per sudo frei.
struct TuerEinrichtenBlatt: View {
    @ObservedObject var haus: Haus
    @Environment(\.dismiss) private var zu
    @State private var code: String?
    @State private var fehler: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Damit nur du mit Face ID die Haustür öffnen kannst, legt Nova einen Schlüssel im Sicherheitschip deines iPhones an. Er verlässt das iPhone nie.")
                }
                if let c = code {
                    Section("Prüfcode") {
                        Text(c).font(.system(.title2, design: .monospaced).weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    Section("Jetzt am Nova-Server freigeben") {
                        Text("sudo sh ~/Claude/NOVA-Butler-Konzept/tresor/tuer-freigeben.sh").font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        Text("Das Skript zeigt einen Prüfcode. Nur wenn er genau diesem entspricht, mit „ja“ bestätigen.").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if let f = fehler {
                    Section { Text(f).foregroundStyle(.red) }
                } else {
                    Section { Button("Schlüssel anlegen") { Task { do { code = try await haus.richteTuerEin() } catch { fehler = error.localizedDescription } } } }
                }
            }
            .navigationTitle("Haustür einrichten").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu(); Task { await haus.lade() } } } }
        }
        .presentationDetents([.medium, .large])
    }
}
