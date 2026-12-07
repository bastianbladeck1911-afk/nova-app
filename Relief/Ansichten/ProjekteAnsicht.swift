import SwiftUI

/// Projekte: eine Übersicht; das erste Projekt ist das Trading Lab. Alles dort ist Spielgeld.
struct ProjekteAnsicht: View {
    var welt: Welt
    let lage: Wandlage
    @State private var lab: Lab? = nil
    @State private var fehler: String? = nil
    @State private var offen: String? = nil            // aufgeklappter Bot
    @State private var sendet = false
    @State private var systemOffen = false
    @State private var ttsgOffen = false
    @State private var verbindungenOffen = false
    @State private var schluesselOffen = false

    var body: some View {
        Bereich(lage: lage, neuLaden: { await frischeKurse() }) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                if welt.labOffen { labSeite(spalte) } else { uebersicht }
            }
        }
        .task {
            while !Task.isCancelled {
                await lade()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var uebersicht: some View {
        VStack(alignment: .leading, spacing: 0) {
            Kopf(name: "Projekte", stand: "2")
            Button {
                guard !lage.wischt else { return }
                welt.labOffen = true
                Klopfen.an()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Trading Lab").font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                        Spacer()
                        Pfeil()
                    }
                    Text(kurzstand).font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    Text("Bots handeln mit Spielgeld und lernen aus Fehlern.").font(Schrift.neben).foregroundStyle(Farbe.tinte3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nische(radius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 18)

            Button {
                guard !lage.wischt else { return }
                systemOffen = true
                Klopfen.an()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Nova-Server").font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                        Spacer()
                        Pfeil()
                    }
                    Text("Übersicht und Tresor").font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    Text("Was läuft, was kaputt ist und welche Zugänge es gibt.").font(Schrift.neben).foregroundStyle(Farbe.tinte3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nische(radius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)

            Button {
                guard !lage.wischt else { return }
                ttsgOffen = true
                Klopfen.an()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("TTSG-Website").font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                        Spacer()
                        Pfeil()
                    }
                    Text("Prüfung auf Knopfdruck").font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    Text("Erreichbarkeit, Links, Datenschutz und Sicherheit der Seite.").font(Schrift.neben).foregroundStyle(Farbe.tinte3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nische(radius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)

            Button {
                guard !lage.wischt else { return }
                verbindungenOffen = true
                Klopfen.an()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Verbindungen").font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                        Spacer()
                        Pfeil()
                    }
                    Text("Wer worauf zugreifen darf").font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    Text("KIs und Dienste mit ihren Rechten.").font(Schrift.neben).foregroundStyle(Farbe.tinte3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nische(radius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            Button {
                guard !lage.wischt else { return }
                schluesselOffen = true
                Klopfen.an()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Schlüsseltest").font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                        Spacer()
                        Pfeil()
                    }
                    Text("Nova OS: Unterschrift mit Face ID").font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    Text("Nur ein Test, ohne Rechte.").font(Schrift.neben).foregroundStyle(Farbe.tinte3)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nische(radius: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
        }
        .sheet(isPresented: $systemOffen) { SystemAnsicht() }
        .sheet(isPresented: $ttsgOffen) { TtsgAnsicht() }
        .sheet(isPresented: $verbindungenOffen) { VerbindungenAnsicht() }
        .sheet(isPresented: $schluesselOffen) { SchluesselAnsicht() }
    }

    private var kurzstand: String {
        guard let l = lab else { return fehler ?? "lädt …" }
        if l.bots.isEmpty { return l.an ? "Erster Bot wird entworfen" : "Noch nicht gestartet" }
        return "\(l.aktive.count) \(l.aktive.count == 1 ? "Bot" : "Bots") · \(euro(l.vermoegen)) · \(l.an ? "läuft" : "pausiert")"
    }

    @ViewBuilder
    private func labSeite(_ spalte: CGFloat) -> some View {
        Button { welt.labOffen = false; Klopfen.reiter() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                Text("Projekte").font(Schrift.taste)
            }
            .foregroundStyle(Farbe.tinte2)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Kopf(name: "Trading Lab", stand: lab?.stand.flatMap { $0 > 0 ? "Spielgeld · Kurse \(uhrzeit($0))" : nil } ?? "Spielgeld")

        if let l = lab {
            Erhaben(text: euro(l.vermoegen), groesse: 76, laufweite: -1.5, hoehe: 70, platz: spalte, licht: .streif(.zahl))
                .padding(.top, 12)
            Text(l.eingezahlt > 0 ? "eingesetzt \(euro(l.eingezahlt)) · Ergebnis \(mitZeichen(l.vermoegen - l.eingezahlt))" : "Start mit 100 € je Bot")
                .font(Schrift.neben).foregroundStyle(Farbe.tinte2).padding(.top, 6)

            Button { schalte(l.an ? "pause" : "start", nil) } label: {
                Pille(text: l.an ? "Lab pausieren" : (l.bots.isEmpty ? "Lab starten" : "Lab fortsetzen"), an: !l.an, licht: .gewaehlt(id: "lab", an: !l.an))
            }
            .buttonStyle(.plain).disabled(sendet).padding(.top, 14)

            if let f = fehler { NovaSatz(text: f).padding(.top, 14) }
            if l.gesucht > 0 && l.an {
                NovaSatz(text: l.gesucht == 1 ? "Ein neuer Bot wird entworfen und an alten Kursen getestet." : "\(l.gesucht) neue Bots werden entworfen.").padding(.top, 14)
            }

            ForEach(l.aktive) { b in bot(b) }

            if !l.archiv.isEmpty {
                Abschnitt(titel: "Archiv", stand: "\(l.archiv.count)")
                ForEach(l.archiv) { b in bot(b) }
            }
            if !l.gelesen.isEmpty {
                Abschnitt(titel: "Von Tradern gelesen")
                Text(l.gelesen).font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
            if !l.ereignisse.isEmpty {
                Abschnitt(titel: "Verlauf")
                ForEach(Array(l.ereignisse.prefix(8).enumerated()), id: \.offset) { _, e in
                    Text("\(tag(e.zeit))  \(e.text)").font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
            }
        } else {
            NovaSatz(text: fehler ?? "Ich hole den Stand.").padding(.top, 22)
        }
    }

    @ViewBuilder
    private func bot(_ b: LabBot) -> some View {
        let auf = offen == b.id
        VStack(alignment: .leading, spacing: 0) {
            Abschnitt(titel: "Bot \(b.nummer) · Generation \(b.generation)",
                      stand: b.status == "archiv" ? "beendet" : (b.status == "pause" ? "pausiert" : "Tag \(b.tage + 1) von 28"),
                      ruft: b.status == "pause")
            Button { offen = auf ? nil : b.id; Klopfen.reiter() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(b.name).font(Schrift.zeile).foregroundStyle(Farbe.tinte).lineLimit(2)
                        Spacer(minLength: 8)
                        Text(euro(b.wert)).font(Schrift.titel).monospacedDigit().foregroundStyle(Farbe.tinte)
                    }
                    HStack {
                        Text(b.art).font(Schrift.neben).foregroundStyle(Farbe.tinte2).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(prozent(b.veraenderung)).font(Schrift.neben).monospacedDigit()
                            .foregroundStyle(b.veraenderung < 0 ? Farbe.akzent : Farbe.tinte2)
                    }
                    if let v = b.vergleich {
                        Text("Nur halten (S&P 500 und Bitcoin): \(prozent(v))").font(Schrift.s(13, .medium)).foregroundStyle(Farbe.tinte3)
                    }
                    if b.verlauf.count > 2 {
                        Kurve(werte: b.verlauf).stroke(Farbe.akzent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                            .frame(height: 44).padding(.top, 6)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.top, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let e = b.ende {
                Text("Ende: \(e.grund)").font(Schrift.neben).foregroundStyle(Farbe.tinte2).padding(.top, 4)
            }
            if auf {
                if !b.idee.isEmpty { NovaSatz(text: b.idee).padding(.top, 10) }
                if let e = b.ende {
                    ForEach(e.lehren, id: \.self) { s in zeile("Gelernt: " + s) }
                }
                if !b.positionen.isEmpty {
                    Text("Offen").font(Schrift.etikett).foregroundStyle(Farbe.tinte).padding(.top, 12)
                    ForEach(Array(b.positionen.enumerated()), id: \.offset) { _, p in zeile("\(p.markt) · \(p.seite) · Hebel \(p.hebel) · \(mitZeichen(p.ergebnis))") }
                }
                if !b.trades.isEmpty {
                    Text("Zuletzt abgeschlossen").font(Schrift.etikett).foregroundStyle(Farbe.tinte).padding(.top, 12)
                    ForEach(Array(b.trades.enumerated()), id: \.offset) { _, t in zeile("\(t.markt) · \(t.seite) · \(mitZeichen(t.ergebnis)) · \(t.grund)") }
                }
                if b.status != "archiv" {
                    Button { schalte(b.status == "pause" ? "start" : "pause", b.id) } label: {
                        Pille(text: b.status == "pause" ? "Bot fortsetzen" : "Bot pausieren")
                    }
                    .buttonStyle(.plain).disabled(sendet).padding(.top, 12)
                }
            }
        }
    }

    private func zeile(_ s: String) -> some View {
        Text(s).font(Schrift.neben).monospacedDigit().foregroundStyle(Farbe.tinte2)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 5)
    }

    private func lade() async {
        guard !welt.beispiel else { fehler = "In dieser Fassung bin ich nicht mit dem Nova-Server verbunden."; return }
        do {
            lab = try await Verbindung.hole("lab", als: Lab.self)
            fehler = nil
        } catch {
            fehler = "Ich erreiche das Lab gerade nicht."
        }
    }

    /// Runtergezogen: der Nova-Server holt neue Kurse, dann wird der Stand gelesen.
    private func frischeKurse() async {
        if !welt.beispiel, (try? await Verbindung.schicke("lab", ["aktion": "neu"], als: Lab.self)) != nil {
            try? await Task.sleep(for: .seconds(4))
        }
        await lade()
    }

    private func uhrzeit(_ s: Double) -> String { Date(timeIntervalSince1970: s).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }

    private func schalte(_ aktion: String, _ bot: String?) {
        sendet = true
        Klopfen.an()
        Task {
            var d: [String: Any] = ["aktion": aktion]
            if let bot { d["bot"] = bot }
            do {
                lab = try await Verbindung.schicke("lab", d, als: Lab.self)
                fehler = nil
            } catch {
                fehler = "Das hat nicht geklappt: \(error.localizedDescription)"
            }
            sendet = false
        }
    }

    private func euro(_ w: Double) -> String { String(format: "%.2f €", w).replacingOccurrences(of: ".", with: ",") }
    private func mitZeichen(_ w: Double) -> String { (w >= 0 ? "+" : "") + euro(w) }
    private func prozent(_ a: Double) -> String { String(format: "%+.1f %%", a * 100).replacingOccurrences(of: ".", with: ",") }
    private func tag(_ s: Double) -> String { Date(timeIntervalSince1970: s).formatted(.dateTime.day(.twoDigits).month(.twoDigits)) }
}

private struct Kurve: Shape {
    let werte: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard werte.count > 1, let unten = werte.min(), let oben = werte.max() else { return p }
        let spanne = max(oben - unten, max(oben, 1) * 0.02)
        let mitte = (oben + unten) / 2
        for (i, w) in werte.enumerated() {
            let punkt = CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(werte.count - 1),
                                y: r.midY - r.height * CGFloat((w - mitte) / spanne))
            if i == 0 { p.move(to: punkt) } else { p.addLine(to: punkt) }
        }
        return p
    }
}

// MARK: Was der Kern zum Lab liefert

struct Lab: Decodable {
    var an: Bool
    var eingezahlt: Double
    var vermoegen: Double
    var gesucht: Int
    var bots: [LabBot]
    var ereignisse: [LabEreignis]
    var gelesen: String
    var stand: Double?
    var aktive: [LabBot] { bots.filter { $0.status != "archiv" }.sorted { $0.nummer < $1.nummer } }
    var archiv: [LabBot] { bots.filter { $0.status == "archiv" } }
}

struct LabBot: Decodable, Identifiable {
    var id: String
    var nummer: Int
    var generation: Int
    var status: String
    var name: String
    var idee: String
    var art: String
    var wert: Double
    var veraenderung: Double
    var vergleich: Double?
    var tage: Int
    var verlauf: [Double]
    var positionen: [LabPosition]
    var trades: [LabTrade]
    var ende: LabEnde?
}

struct LabPosition: Decodable { var markt: String; var seite: String; var hebel: Int; var ergebnis: Double }
struct LabTrade: Decodable { var markt: String; var seite: String; var ergebnis: Double; var grund: String }
struct LabEnde: Decodable { var grund: String; var lehren: [String] }
struct LabEreignis: Decodable { var zeit: Double; var text: String }
