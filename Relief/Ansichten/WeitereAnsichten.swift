import SwiftUI

/// Aufträge: der Stand des laufenden Auftrags steht erhaben in der Wand. Rille mit blauem Licht = Nova arbeitet.
struct AuftraegeAnsicht: View {
    var welt: Beispielwelt
    let lage: Wandlage

    var body: some View {
        Bereich(lage: lage) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Aufträge", stand: welt.auftragsStand)
                if let h = welt.held {
                    Abschnitt(titel: h.zustand == .frage ? "Wartet auf dich" : "Läuft gerade", stand: "")
                    Erhaben(text: prozent(h.anteil), groesse: 124, laufweite: -2, hoehe: 114, platz: spalte, licht: .streif(.zahl))
                        .padding(.top, 4)
                        .padding(.leading, -4)
                    Text(h.titel).font(Schrift.haupt).kerning(-0.7).foregroundStyle(Farbe.tinte).padding(.top, 6)
                    let schritt = min(h.schritte.count - 1, Int(h.anteil * Double(h.schritte.count)))
                    if schritt >= 0 {
                        Text("Jetzt: " + h.schritte[schritt]).font(.system(size: 15, weight: .medium)).foregroundStyle(Farbe.tinte2).padding(.top, 1)
                    }
                    Color.clear.frame(height: 14)
                        .nische(tiefe: Tiefe.rille, radius: 7, licht: .balken(id: "held", anteil: Float(h.anteil), ruft: h.zustand == .frage, an: true))
                        .padding(.top, 10)
                }
                Abschnitt(titel: "Alle", stand: "\(welt.auftraege.count)")
                ForEach(welt.auftraege) { a in
                    HStack(spacing: 12) {
                        Text(a.titel).font(Schrift.zeile).kerning(-0.16).lineLimit(1).foregroundStyle(Farbe.tinte)
                        Spacer(minLength: 8)
                        Text(a.zustand == .geplant ? "geplant" : prozent(a.anteil))
                            .font(Schrift.neben).monospacedDigit().foregroundStyle(a.zustand == .frage ? Farbe.akzent : Farbe.tinte2)
                    }
                    .frame(minHeight: 36)
                }
                Hinweis(text: "Aufträge geben und Rückfragen beantworten folgt in Etappe 3.")
            }
        }
    }
}

/// Chat: NOVA steht im Licht, wenn sie bereit ist.
struct ChatAnsicht: View {
    let lage: Wandlage

    var body: some View {
        Bereich(lage: lage) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Chat", stand: "noch nicht verbunden")
                Erhaben(text: "NOVA", groesse: 58, laufweite: 1.16, hoehe: 54, platz: spalte, licht: .streif(.titel))
                    .padding(.top, 8)
                    .padding(.leading, -2)
                NovaSatz(text: "Hier sprichst und schreibst du mit mir. Das Gespräch folgt in Etappe 1.")
                    .padding(.top, 22)
            }
        }
    }
}

struct Hinweis: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18)
    }
}
