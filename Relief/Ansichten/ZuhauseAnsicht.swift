import SwiftUI
import UIKit

/// Zuhause: Raumname leicht erhaben, jede Lampe eine Nische. Leuchtet die Nische in der Lampenfarbe, ist die Lampe an.
/// Tippen schaltet · seitlich ziehen dimmt · halten öffnet.
struct ZuhauseAnsicht: View {
    var welt: Welt
    let lage: Wandlage
    @State private var offen: String? = nil            // Lampe, deren Detailblatt offen ist
    @State private var zug: [String: Zug] = [:]

    /// Ein Fingerzug auf einer Lampe. Einmal entschieden bleibt entschieden: Dimmen (`start` gesetzt) oder Blättern.
    private struct Zug {
        var beginn: CGPoint
        var start: Int?
    }

    var body: some View {
        Bereich(lage: lage, neuLaden: { await welt.frische() }) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Zuhause", stand: welt.hausStand)

                szenenReihen(freieSzenen, je: 4).padding(.top, freieSzenen.isEmpty ? 0 : 10)

                ForEach(raeume) { r in raum(r, breite: spalte) }

                if welt.raeume.isEmpty {
                    NovaSatz(text: welt.verbunden ? "Ich sehe gerade keine Lampen." : "Ich erreiche den Nova-Server gerade nicht.")
                        .padding(.top, 22)
                } else {
                    Text("Tippen schaltet · seitlich ziehen dimmt · halten öffnet")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte3)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                }
            }
        }
        .sheet(isPresented: Binding(get: { offen != nil }, set: { if !$0 { offen = nil } })) {
            if let id = offen, let l = welt.lampe(id) {
                Lampenblatt(welt: welt, lampe: l, raum: welt.raeume.first { $0.lampen.contains { $0.id == id } }?.name ?? "")
                    .presentationDetents([.height(l.tv ? 150 : (l.farbig ? 310 : 230))])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
                    .presentationCornerRadius(30)
            }
        }
    }

    /// Feste Reihenfolge: erst wo man wohnt; Unbekanntes dahinter wie geliefert, reine Gerätesammlungen zuletzt.
    private var raeume: [Raum] {
        let folge = ["Wohnen", "Essen", "Küche", "Schlafen"]
        func rang(_ r: Raum) -> Int { !r.lampen.isEmpty && r.lampen.allSatisfy(\.tv) ? folge.count + 1 : (folge.firstIndex(of: r.name) ?? folge.count) }
        return welt.raeume.enumerated().sorted { (rang($0.element), $0.offset) < (rang($1.element), $1.offset) }.map(\.element)
    }

    /// Szenen ohne (sichtbaren) Raum stehen oben, alle anderen unter ihrem Raum.
    private var freieSzenen: [Szene] { welt.szenen.filter { s in !welt.raeume.contains { $0.name == s.raum } } }

    @ViewBuilder
    private func szenenReihen(_ szenen: [Szene], je: Int) -> some View {
        let reihen = stride(from: 0, to: szenen.count, by: je).map { Array(szenen[$0..<min($0 + je, szenen.count)]) }
        VStack(spacing: 9) {
            ForEach(reihen.indices, id: \.self) { i in
                HStack(spacing: 9) {
                    ForEach(reihen[i]) { s in
                        let gilt = welt.beispiel ? welt.szeneGiltImBeispiel(s) : s.gilt
                        Button {
                            guard !lage.wischt else { return }
                            welt.stelle(s)
                            Klopfen.an()
                        } label: {
                            Pille(text: s.name, an: gilt, licht: .gewaehlt(id: s.id, an: gilt))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(s.raum.isEmpty ? s.name : "\(s.raum) \(s.name)")
                        .accessibilityAddTraits(gilt ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// Ein Raum: Name, Lampen im Zweierraster (eine übrige Kachel nimmt die ganze Breite), darunter seine Szenen.
    @ViewBuilder
    private func raum(_ r: Raum, breite: CGFloat) -> some View {
        let lampen = r.lampen.filter { !$0.tv }
        let reihen = stride(from: 0, to: lampen.count, by: 2).map { Array(lampen[$0..<min($0 + 2, lampen.count)]) }
        let szenen = welt.szenen.filter { $0.raum == r.name }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Raumname(name: lampen.isEmpty && !r.lampen.isEmpty ? "Geräte" : r.name)
                Spacer(minLength: 0)
                if !r.info.isEmpty {
                    HStack(spacing: 6) {
                        if r.meldet { Circle().fill(Farbe.akzent).frame(width: 7, height: 7) }
                        Text(r.info).font(Schrift.neben).foregroundStyle(Farbe.tinte2).lineLimit(1)
                    }
                    .fixedSize()
                }
            }
            .padding(.bottom, 1)
            ForEach(reihen.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    // Heißt die einzige Lampe wie der Raum, steht dort nur „Licht“
                    ForEach(reihen[i]) { l in kachel(l, name: lampen.count == 1 && l.kurz == r.name ? "Licht" : l.kurz) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, i == 0 ? 8 : 10)
            }
            ForEach(r.lampen.filter { $0.tv }) { l in kachel(l, name: l.kurz).fixedSize(horizontal: false, vertical: true).padding(.top, 9) }
            if !szenen.isEmpty { szenenReihen(szenen, je: 3).padding(.top, 9) }
        }
        .frame(width: breite, alignment: .leading)
        .padding(.top, 22)
    }

    /// NISCHE = Taste. Tippen schaltet, seitlich ziehen dimmt, halten öffnet das Detailblatt.
    private func kachel(_ l: Lampe, name: String) -> some View {
        let matt = l.an && !l.tv && l.hell < 50
        let tinte = l.an ? (matt || l.tv ? Farbe.tinte : Farbe.anTinte) : Farbe.tinte2
        let stand = !l.erreichbar ? "Nicht erreichbar" : (!l.an ? "Aus" : (l.tv ? "An" : "\(l.hell) %"))
        return Group {
            if l.tv {
                HStack {
                    Text(name).font(.system(size: 16, weight: .bold)).kerning(-0.24).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(stand).font(Schrift.neben).monospacedDigit().opacity(0.75)
                }
                .frame(height: 50)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // Namen werden nie abgeschnitten: lieber zwei Zeilen und etwas kleiner
                    Text(name).font(.system(size: 16, weight: .bold)).kerning(-0.24).lineLimit(2).minimumScaleFactor(0.72)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(stand).font(Schrift.neben).monospacedDigit().opacity(0.75).lineLimit(1)
                }
                .frame(minHeight: 64)
                .padding(.vertical, 2)
            }
        }
        .foregroundStyle(tinte)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // Lampenfarbe = Lampe. Der Fernseher ist keine Lampe: er zeigt „an“ mit dem weißen Licht, nie mit Blau (Blau = Nova arbeitet).
        .nische(radius: 18, licht: l.tv ? .gewaehlt(id: l.id, an: l.an, radius: 18) : .lampe(id: l.id, farbe: l.rgb, hell: Float(l.hell) / 100, an: l.an, radius: 18))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture {
            guard !lage.blaettert else { return }      // Antippen zum Anhalten des Blätterns schaltet nichts
            welt.schalte(l.id)
            l.an ? Klopfen.aus() : Klopfen.an()
        }
        .onLongPressGesture(minimumDuration: 0.4) {
            Klopfen.reiter()
            offen = l.id
        }
        .simultaneousGesture(DragGesture(minimumDistance: 18).onChanged { g in
            guard l.dimmbar else { return }
            // Die Richtung wird nur am Anfang entschieden; wer senkrecht losgezogen hat, dimmt auch später nicht.
            // Ein neuer Beginn ersetzt einen Zug, den das Blättern ohne Ende abgebrochen hat.
            if zug[l.id]?.beginn != g.startLocation {
                let quer = abs(g.translation.width) > abs(g.translation.height) * 2 && !lage.blaettert
                    && (l.an || g.translation.width > 0)   // nach links macht eine ausgeschaltete Lampe nicht an
                zug[l.id] = Zug(beginn: g.startLocation, start: quer ? (l.an ? l.hell : 0) : nil)
            }
            guard let start = zug[l.id]?.start else { return }
            lage.gedimmt = Date()                     // Ziehen auf einer Lampe dimmt – der Bereich wechselt dabei nicht
            welt.dimme(l.id, auf: start + Int(g.translation.width / 2.2), fertig: false)
        }.onEnded { g in
            guard let start = zug.removeValue(forKey: l.id)?.start else { return }
            lage.gedimmt = Date()
            welt.dimme(l.id, auf: start + Int(g.translation.width / 2.2), fertig: true)
            Klopfen.an()
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l.kurz)
        .accessibilityValue(stand)
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { richtung in
            guard l.dimmbar else { return }
            welt.dimme(l.id, auf: l.hell + (richtung == .increment ? 10 : -10), fertig: true)
        }
    }
}

/// Raumname: klein, hell und gut lesbar, mit einem Hauch Relief – die Lampen bleiben die Hauptsache.
struct Raumname: View {
    let name: String
    var body: some View {
        Text(name.uppercased())
            .font(.system(size: 20, weight: .heavy)).kerning(1.6)
            .foregroundStyle(Farbe.tinte)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 2)
            .shadow(color: .white.opacity(0.12), radius: 0, y: -1)
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Detailblatt: eine Scheibe vor der Wand; darin gelten dieselben Zeichen. Dunkle Mulde = aus, Licht in der Mulde = an.
struct Lampenblatt: View {
    var welt: Welt
    let lampe: Lampe
    let raum: String

    private var farbe: Color { Color(red: Double(lampe.rgb.x), green: Double(lampe.rgb.y), blue: Double(lampe.rgb.z)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lampe.kurz).font(Schrift.titel).kerning(-0.44).foregroundStyle(Farbe.tinte)
                    Text(raum).font(Schrift.neben).foregroundStyle(Farbe.tinte2)
                }
                Spacer(minLength: 0)
                Button {
                    welt.schalte(lampe.id)
                    lampe.an ? Klopfen.aus() : Klopfen.an()
                } label: {
                    ZStack(alignment: lampe.an ? .trailing : .leading) {
                        Capsule().fill(lampe.an ? farbe : Farbe.mulde)
                            .shadow(color: lampe.an ? farbe.opacity(0.7) : .clear, radius: 9)
                        Circle().fill(lampe.an ? Color.white : Farbe.wand).frame(width: 28, height: 28).padding(4)
                            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    }
                    .frame(width: 62, height: 36)
                    .animation(.snappy(duration: 0.25), value: lampe.an)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lampe.an ? "Ausschalten" : "Einschalten")
            }
            if lampe.dimmbar {
                GeometryReader { g in
                    let anteil = lampe.an ? CGFloat(lampe.hell) / 100 : 0
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 22).fill(Farbe.mulde)
                        Rectangle().fill(farbe).frame(width: g.size.width * anteil)
                        HStack {
                            Text("Helligkeit").font(.system(size: 16, weight: .bold))
                            Spacer()
                            Text(lampe.an ? "\(lampe.hell) %" : "Aus").font(Schrift.titel).monospacedDigit()
                        }
                        .foregroundStyle(anteil > 0.55 ? Farbe.anTinte : Farbe.tinte)
                        .padding(.horizontal, 20)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { z in
                        welt.dimme(lampe.id, auf: Int((z.location.x / g.size.width * 100).rounded()), fertig: false)
                    }.onEnded { z in
                        welt.dimme(lampe.id, auf: Int((z.location.x / g.size.width * 100).rounded()), fertig: true)
                        Klopfen.an()
                    })
                }
                .frame(height: 60)
                .padding(.top, 18)
                .accessibilityElement()
                .accessibilityLabel("Helligkeit")
                .accessibilityValue("\(lampe.hell) Prozent")
            }
            if lampe.farbig {
                HStack {
                    ForEach(Lampenfarben.alle.indices, id: \.self) { i in
                        let f = Lampenfarben.alle[i].rgb
                        Button {
                            welt.faerbe(lampe.id, i)
                            Klopfen.an()
                        } label: {
                            Circle().fill(Color(red: Double(f.x), green: Double(f.y), blue: Double(f.z)))
                                .frame(width: 44, height: 44)
                                .overlay(Circle().strokeBorder(.black.opacity(0.14), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Lampenfarben.alle[i].name)
                        if i < Lampenfarben.alle.count - 1 { Spacer(minLength: 0) }
                    }
                }
                .padding(.top, 18)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 26)
    }
}
