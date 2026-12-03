import SwiftUI
import UIKit

/// Zuhause: Raumname erhaben, jede Lampe eine Nische. Leuchtet die Nische in der Lampenfarbe, ist die Lampe an.
struct ZuhauseAnsicht: View {
    @Bindable var welt: Beispielwelt
    let lage: Wandlage

    var body: some View {
        Bereich(lage: lage) { spalte in
            VStack(alignment: .leading, spacing: 0) {
                Kopf(name: "Zuhause", stand: welt.hausStand)

                HStack(spacing: 9) {
                    ForEach(welt.szenen) { s in
                        let gilt = welt.szeneGilt(s)
                        Button {
                            welt.stelle(s)
                            s.hell.isEmpty ? Klopfen.aus() : Klopfen.an()
                        } label: {
                            Pille(text: s.name, an: gilt, licht: .gewaehlt(id: s.name, an: gilt))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(gilt ? .isSelected : [])
                    }
                }
                .padding(.top, 10)

                ForEach(zeilen, id: \.first!.id) { zeile in
                    if zeile.count == 2 {
                        HStack(alignment: .top, spacing: 14) {
                            raum(zeile[0], breite: (spalte - 14) / 2, gross: 48)
                            raum(zeile[1], breite: (spalte - 14) / 2, gross: 48)
                        }
                    } else {
                        raum(zeile[0], breite: spalte, gross: 62)
                    }
                }

                Text("Tippen schaltet")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Farbe.tinte3)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
            }
        }
    }

    /// Zwei halbe Räume hintereinander teilen sich eine Zeile.
    private var zeilen: [[Raum]] {
        var aus: [[Raum]] = []
        var i = 0
        while i < welt.raeume.count {
            if welt.raeume[i].halb, i + 1 < welt.raeume.count, welt.raeume[i + 1].halb {
                aus.append([welt.raeume[i], welt.raeume[i + 1]]); i += 2
            } else {
                aus.append([welt.raeume[i]]); i += 1
            }
        }
        return aus
    }

    @ViewBuilder
    private func raum(_ r: Raum, breite: CGFloat, gross: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 12) {
                Erhaben(text: r.name.uppercased(), groesse: gross, laufweite: gross * 0.01, hoehe: gross * 0.9,
                        platz: breite - infoBreite(r))
                    .padding(.leading, -gross * 0.04)
                Spacer(minLength: 0)
                if !r.info.isEmpty {
                    HStack(spacing: 6) {
                        if r.meldet { Circle().fill(Farbe.akzent).frame(width: 7, height: 7) }
                        Text(r.info).font(Schrift.neben).foregroundStyle(Farbe.tinte2).lineLimit(1)
                    }
                    .fixedSize()
                    .padding(.bottom, 6)
                }
            }
            HStack(spacing: 9) {
                ForEach(r.lampen.filter { !$0.tv }) { l in kachel(l) }
            }
            .padding(.top, 8)
            ForEach(r.lampen.filter { $0.tv }) { l in kachel(l).padding(.top, 9) }
        }
        .frame(width: breite, alignment: .leading)
        .padding(.top, 18)
    }

    /// Platz, den die Info rechts neben dem Raumnamen braucht
    private func infoBreite(_ r: Raum) -> CGFloat {
        guard !r.info.isEmpty else { return 0 }
        let b = (r.info as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 14, weight: .medium)]).width
        return ceil(b) + (r.meldet ? 13 : 0) + 28      // Text, Punkt, Abstand und etwas Luft, damit die Info nie abgeschnitten wird
    }

    /// NISCHE = Taste. Tippen schaltet.
    private func kachel(_ l: Lampe) -> some View {
        let matt = l.an && !l.tv && l.hell < 50
        let tinte = l.an ? (matt ? Farbe.tinte : Farbe.anTinte) : Farbe.tinte2
        let stand = !l.an ? "Aus" : (l.tv ? "An" : "\(l.hell) %")
        return Button {
            welt.schalte(l.id)
            l.an ? Klopfen.aus() : Klopfen.an()
        } label: {
            Group {
                if l.tv {
                    HStack {
                        Text(l.kurz).font(.system(size: 16, weight: .bold)).kerning(-0.24).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(stand).font(Schrift.neben).monospacedDigit().opacity(0.75)
                    }
                    .frame(height: 50)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(l.kurz).font(.system(size: 16, weight: .bold)).kerning(-0.24).lineLimit(1)
                        Text(stand).font(Schrift.neben).monospacedDigit().opacity(0.75)
                    }
                    .frame(height: 64)
                }
            }
            .foregroundStyle(tinte)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nische(radius: 18, licht: .lampe(id: l.id, farbe: Lampenfarben.alle[l.farbe].rgb, hell: Float(l.hell) / 100, an: l.an, tv: l.tv))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l.kurz)
        .accessibilityValue(stand)
    }
}
