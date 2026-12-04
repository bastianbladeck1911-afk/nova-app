import SwiftUI

/// Heute: der nächste Termin steht erhaben in der Wand, darunter was danach kommt.
struct HeuteAnsicht: View {
    var welt: Welt
    let lage: Wandlage
    let minuten: Int
    let datum: Date
    var gehe: (Bereichswahl) -> Void

    private var naechster: (termin: Termin, laeuft: Bool)? {
        if let t = welt.termine.first(where: { $0.von <= minuten && $0.bis > minuten }) { return (t, true) }
        if let t = welt.termine.first(where: { $0.von > minuten }) { return (t, false) }
        return nil
    }

    private var wann: String {
        guard let n = naechster else { return "nichts mehr geplant" }
        if n.laeuft { return "bis " + uhrzeit(n.termin.bis) }
        let in_ = n.termin.von - minuten
        if in_ < 60 { return "in \(in_) Min" }
        let std = "in \(in_ / 60) Std"
        return in_ % 60 > 0 ? std + " \(in_ % 60) Min" : std
    }

    private var erinnerungsStand: String {
        let offen = welt.erinnerungen.filter { !$0.erledigt }.count
        let fertig = welt.erinnerungen.count - offen
        if offen == 0 { return "alles erledigt" }
        return fertig > 0 ? "\(offen) offen · \(fertig) erledigt" : "\(offen) offen"
    }

    /// Nova spricht: ein Satz zur Lage, nur wenn es etwas zu sagen gibt.
    private var satz: String? {
        if !welt.wetter.isEmpty { return welt.wetter }
        if !welt.verbunden { return "Ich erreiche den Nova-Server gerade nicht. Termine und Erinnerungen stimmen trotzdem." }
        if welt.wartetAufDich { return "Ein Auftrag wartet auf deine Antwort." }
        return nil
    }

    private var datumText: String {
        datum.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE")))
    }

    private func etikett(_ n: (termin: Termin, laeuft: Bool)?) -> String {
        guard let n else { return "Heute" }
        return n.laeuft ? "Jetzt" : "Als Nächstes"
    }

    var body: some View {
        let n = naechster
        let rest = welt.termine.filter { $0.bis > minuten && $0.id != n?.termin.id }

        Bereich(lage: lage, neuLaden: { await welt.frische(); await welt.ladeKalender() }) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Heute", stand: datumText)
                Abschnitt(titel: etikett(n), stand: wann)

                // ERHABEN: die Uhrzeit des nächsten Termins, im weißen Licht
                Erhaben(text: uhrzeit(n?.termin.von ?? minuten), groesse: 128, laufweite: -3, hoehe: 118, platz: spalte, licht: .streif(.held))
                    .padding(.top, 2)
                    .padding(.leading, -5)
                Text(n?.termin.titel ?? "Freie Zeit")
                    .font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte)
                    .padding(.top, 6)
                Text(n?.termin.ort ?? "")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Farbe.tinte2)
                    .padding(.top, 1)
                if let satz {
                    NovaSatz(text: satz).padding(.top, 12)
                }
                Color.clear.frame(height: 24)

                if !rest.isEmpty {
                    Abschnitt(titel: "Danach", stand: rest.count == 1 ? "1 Termin" : "\(rest.count) Termine")
                    ForEach(rest) { t in
                        HStack(spacing: 12) {
                            Text(uhrzeit(t.von)).font(.system(size: 16, weight: .heavy)).monospacedDigit().frame(width: 50, alignment: .leading)
                            Text(t.titel).font(Schrift.zeile).kerning(-0.16).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(t.ort).font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte2).lineLimit(1)
                        }
                        .foregroundStyle(Farbe.tinte)
                        .frame(minHeight: 36)
                        .accessibilityElement(children: .combine)
                    }
                }

                Abschnitt(titel: "Erinnerungen", stand: erinnerungsStand)
                ForEach(welt.erinnerungen) { e in
                    if !e.erledigt || e.id == ebenErledigt {
                        Button {
                            guard !lage.wischt else { return }
                            welt.hakeAb(e.id)
                            ebenErledigt = e.erledigt ? nil : e.id
                            e.erledigt ? Klopfen.aus() : Klopfen.an()
                        } label: {
                            HStack(spacing: 12) {
                                Haken(voll: e.erledigt)
                                Text(e.titel).font(Schrift.zeile).kerning(-0.16).lineLimit(1).opacity(e.erledigt ? 0.45 : 1)
                                Spacer(minLength: 8)
                                Text(e.bis).font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte2)
                            }
                            .foregroundStyle(Farbe.tinte)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(e.titel + (e.erledigt ? ", erledigt" : ""))
                        .accessibilityHint("Tippen hakt ab")
                    }
                }

                Button { gehe(.zuhause) } label: {
                    Abschnitt(titel: "Zuhause", stand: welt.hausStandMitOrt, pfeil: true).padding(.bottom, 3).contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button { gehe(.auftraege) } label: {
                    VStack(spacing: 0) {
                        Abschnitt(titel: "Aufträge", stand: welt.auftragsStand, pfeil: true, ruft: welt.wartetAufDich).padding(.bottom, 3)
                        if let h = welt.held {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(h.titel).font(Schrift.zeile).kerning(-0.16).lineLimit(1).foregroundStyle(Farbe.tinte)
                                Spacer(minLength: 0)
                                Text(h.rest.isEmpty ? prozent(h.anteil) : prozent(h.anteil) + " · " + h.rest).font(Schrift.neben).monospacedDigit().foregroundStyle(Farbe.tinte2)
                            }
                            .padding(.top, 2)
                            // RILLE mit blauem Licht: Nova arbeitet
                            Color.clear.frame(height: 12)
                                .nische(tiefe: Tiefe.rille, radius: 6, licht: .balken(id: "heute", anteil: Float(h.anteil), ruft: h.zustand == .frage, an: h.zustand == .laeuft || h.zustand == .frage))
                                .padding(.top, 8)
                                .padding(.bottom, 6)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @State private var ebenErledigt: String? = nil
}
