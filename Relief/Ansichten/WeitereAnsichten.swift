import SwiftUI

/// Aufträge: der Stand des wichtigsten Auftrags steht erhaben in der Wand.
/// Blaues Licht in der Rille = Nova arbeitet · oranges Licht = Nova braucht dich.
struct AuftraegeAnsicht: View {
    var welt: Welt
    let lage: Wandlage
    @State private var wartung = false

    var body: some View {
        Bereich(lage: lage) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Aufträge", stand: welt.auftragsStand)
                if let h = welt.held {
                    Abschnitt(titel: h.zustand == .frage ? "Wartet auf dich" : (h.zustand == .laeuft ? "Läuft gerade" : "Fertig"),
                              stand: h.rest, ruft: h.zustand == .frage)
                    Erhaben(text: prozent(h.anteil), groesse: 124, laufweite: -2, hoehe: 114, platz: spalte, licht: .streif(.zahl))
                        .padding(.top, 4)
                        .padding(.leading, -4)
                    Text(h.titel).font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte).padding(.top, 6)
                        .fixedSize(horizontal: false, vertical: true)
                    if h.zustand == .laeuft, !h.stand.isEmpty {
                        Text("Jetzt: " + h.stand).font(.system(size: 15, weight: .medium)).foregroundStyle(Farbe.tinte2).padding(.top, 1)
                    }
                    Color.clear.frame(height: 14)
                        .nische(tiefe: Tiefe.rille, radius: 7,
                                licht: .balken(id: "held", anteil: Float(h.anteil), ruft: h.zustand == .frage, an: h.zustand == .laeuft || h.zustand == .frage))
                        .padding(.top, 10)
                    if let f = h.frage {
                        // Rückfrage: erst was Nova herausgefunden hat, dann die Frage, darunter die Antworten als Tasten
                        if !h.ergebnis.isEmpty { NovaSatz(text: h.ergebnis).padding(.top, 16) }
                        NovaSatz(text: f.text).padding(.top, 16)
                        antworten(h, f)
                    } else if h.zustand != .laeuft, !h.ergebnis.isEmpty {
                        NovaSatz(text: h.ergebnis).padding(.top, 16)
                    }
                } else {
                    NovaSatz(text: "Gerade läuft nichts. Sag mir einfach, was ich erledigen soll.").padding(.top, 22)
                }

                let rest = welt.auftraege.filter { $0.id != welt.held?.id }
                if !rest.isEmpty {
                    Abschnitt(titel: "Außerdem", stand: "\(rest.count)").padding(.top, 8)
                    ForEach(rest) { a in
                        Button {
                            welt.gewaehlterAuftrag = a.id
                            Klopfen.reiter()
                        } label: {
                            HStack(spacing: 12) {
                                Text(a.titel).font(Schrift.zeile).kerning(-0.16).lineLimit(1).foregroundStyle(Farbe.tinte)
                                Spacer(minLength: 8)
                                Text(a.zustand == .frage ? "Frage" : (a.zustand == .fehler ? "Fehler" : (a.zustand == .fertig ? "Fertig" : prozent(a.anteil))))
                                    .font(Schrift.neben).monospacedDigit().foregroundStyle(a.zustand == .frage ? Farbe.akzent : Farbe.tinte2)
                                Pfeil()
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button { wartung = true } label: {
                    Abschnitt(titel: "Wartung", stand: "keine Funde", pfeil: true).padding(.top, 8).padding(.bottom, 3).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $wartung) {
            WartungAnsicht()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.regularMaterial)
                .presentationCornerRadius(30)
        }
    }

    /// Die erste Antwort leuchtet orange: Nova braucht dich.
    @ViewBuilder
    private func antworten(_ a: Auftrag, _ f: Rueckfrage) -> some View {
        let optionen = f.optionen.isEmpty ? ["Ja", "Nein"] : Array(f.optionen.prefix(3))
        HStack(spacing: 9) {
            ForEach(optionen.indices, id: \.self) { i in
                Button {
                    guard !lage.wischt else { return }
                    welt.beantworte(a, mit: optionen[i])
                    Klopfen.an()
                } label: {
                    Text(optionen[i])
                        .font(Schrift.taste).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(i == 0 ? Color.white : Farbe.tinte2)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .nische(radius: 22, licht: i == 0 ? .ruf(id: a.id) : nil)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 11)
        Text("Eine andere Antwort gibst du im Chat oder mit der Sprechtaste.")
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte3)
            .padding(.top, 10)
    }
}

/// Ein Fund aus der Wartung des Nova-Servers. Noch läuft keine Prüfung; das Modell steht bereit.
struct Fund: Identifiable, Decodable {
    enum Dringlichkeit: String, Decodable { case hinweis, bald, dringend }
    var id: String
    var titel: String
    var kurz: String
    var dringlichkeit: Dringlichkeit
    var zeit: String
    /// Kennung einer festen Abhilfe, falls es für diesen Fund eine gibt
    var beheben: String?
}

/// Wartung: vorerst leer. Eine Scheibe vor der Wand, erreichbar über Aufträge.
struct WartungAnsicht: View {
    @State private var funde: [Fund] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Wartung").font(Schrift.titel).kerning(-0.44).foregroundStyle(Farbe.tinte)
            if funde.isEmpty {
                NovaSatz(text: "Hier erscheint später, was mir am Nova-Server auffällt. Noch läuft keine Prüfung.")
                    .padding(.top, 16)
            }
            ForEach(funde) { f in
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.titel).font(Schrift.zeile).foregroundStyle(f.dringlichkeit == .dringend ? Farbe.akzent : Farbe.tinte)
                    Text(f.kurz).font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                }
                .padding(.top, 14)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, 28)
        .task {
            struct Antwort: Decodable { var funde: [Fund] }
            if let a = try? await Verbindung.hole("wartung", als: Antwort.self) { funde = a.funde }
        }
    }
}

/// Chat: NOVA steht im Licht, wenn sie bereit ist. Deine Worte stehen in einer Nische, Nova spricht mit dem orangen Strich.
struct ChatAnsicht: View {
    var welt: Welt
    let lage: Wandlage
    @State private var text = ""
    @FocusState private var schreibt: Bool

    var body: some View {
        VStack(spacing: 0) {
            Bereich(lage: lage) { spalte in
                VStack(alignment: .leading, spacing: 0) {
                    Kopf(name: "Chat", stand: welt.gespraech.last?.wartet == true ? "Nova denkt nach …" : (welt.verbunden ? "Nova ist bereit" : "nicht verbunden"))
                    Erhaben(text: "NOVA", groesse: 58, laufweite: 1.16, hoehe: 54, platz: spalte, licht: .streif(.titel))
                        .padding(.top, 8)
                        .padding(.leading, -2)
                    if welt.gespraech.isEmpty {
                        NovaSatz(text: "Schreib oder sprich einfach drauflos: Licht, Termin, Erinnerung, eine Frage oder ein Auftrag.")
                            .padding(.top, 22)
                    }
                    ForEach(welt.gespraech.suffix(30)) { w in
                        if w.vonNova {
                            NovaSatz(text: w.text.isEmpty ? "…" : w.text)
                                .padding(.trailing, 20)
                                .padding(.top, 14)
                        } else {
                            Text(w.text)
                                .font(.system(size: 16, weight: .medium)).foregroundStyle(Farbe.tinte)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .nische(radius: 20)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.leading, 50)
                                .padding(.top, 14)
                        }
                    }
                }
            }
            // Schreibfeld: eine Nische, steht fest über der Leiste
            HStack(spacing: 6) {
                TextField("Nachricht an Nova", text: $text, axis: .vertical)
                    .font(Schrift.lesen)
                    .lineLimit(1...3)
                    .focused($schreibt)
                    .submitLabel(.send)
                    .onSubmit(sende)
                    .tint(Farbe.akzent)
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button(action: sende) {
                        Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40).background(Circle().fill(Farbe.akzent))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Senden")
                }
            }
            .padding(.leading, 20).padding(.trailing, 6)
            .frame(minHeight: 52)
            .nische(radius: 26)
            .frame(maxWidth: 608)
            .padding(.horizontal, 18)
            .padding(.top, 6)
        }
    }

    private func sende() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        text = ""
        Klopfen.an()
        Task { await welt.eingabe(t) }
    }
}

/// Zuhören: deine Worte wachsen aus der Wand, die Stimme ist das Licht.
struct ZuhoerenAnsicht: View {
    var ohr: Zuhoerer
    let lage: Wandlage

    var body: some View {
        Bereich(lage: lage) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Circle().fill(Farbe.akzent).frame(width: 10, height: 10).opacity(0.4 + 0.6 * Double(ohr.pegel))
                    Text(ohr.hinweis ?? "Ich höre").font(Schrift.titel).kerning(-0.44).foregroundStyle(Farbe.akzent)
                }
                .frame(height: 30)
                let reihen = zeilen(ohr.text, breite: spalte)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(reihen.indices, id: \.self) { i in
                        HStack(spacing: 13) {
                            ForEach(reihen[i].indices, id: \.self) { j in
                                Erhaben(text: reihen[i][j], groesse: 50, laufweite: -0.5, hoehe: 52, platz: spalte,
                                        licht: i == reihen.count - 1 && j == reihen[i].count - 1 ? .streif(.wort) : nil)
                            }
                        }
                    }
                }
                .frame(minHeight: 60, alignment: .topLeading)
                .padding(.top, 22)
                Text("Sprich einfach. Ich sende von selbst, wenn du fertig bist.")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte2)
                    .padding(.top, 16)
            }
        }
    }

    /// Die letzten Worte, umbrochen auf die Spaltenbreite; höchstens fünf Zeilen.
    private func zeilen(_ text: String, breite: CGFloat) -> [[String]] {
        var aus: [[String]] = [[]]
        var belegt: CGFloat = 0
        for wort in text.split(separator: " ").map(String.init) {
            let b = min(breite, Reliefschrift.breite(wort, groesse: 50, laufweite: -0.5))
            if !aus[aus.count - 1].isEmpty, belegt + 13 + b > breite { aus.append([]); belegt = 0 }
            belegt += (aus[aus.count - 1].isEmpty ? 0 : 13) + b
            aus[aus.count - 1].append(wort)
        }
        return Array(aus.suffix(5))
    }
}
