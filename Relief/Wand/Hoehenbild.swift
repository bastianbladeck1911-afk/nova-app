import UIKit

/// Erhabene Schrift: eine Schriftart für Layout und Wand, damit beides deckungsgleich ist.
enum Reliefschrift {
    static func schrift(_ groesse: CGFloat) -> UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: groesse, weight: .heavy)
    }
    static func satz(_ text: String, groesse: CGFloat, laufweite: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: schrift(groesse), .kern: laufweite, .foregroundColor: UIColor.white,
        ])
    }
    /// Breite des Textes; die Laufweite nach dem letzten Zeichen zählt nicht mit.
    static func breite(_ text: String, groesse: CGFloat, laufweite: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ceil(satz(text, groesse: groesse, laufweite: laufweite).size().width - laufweite)
    }
}

/// Höhenbild aus dem Layout: grau = Wandfläche, hell = erhaben, dunkel = vertieft.
enum Hoehenbild {
    static func zeichne(groesse: CGSize, breite: Int, hoehe: Int, stuecke: [WandSzene.Stueck]) -> CGContext? {
        guard breite > 0, hoehe > 0, groesse.width > 0, groesse.height > 0,
              let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.setFillColor(gray: 0.5, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: breite, height: hoehe))
        // Ursprung nach oben links, Einheit Punkte – so wie das Layout rechnet
        ctx.translateBy(x: 0, y: CGFloat(hoehe))
        ctx.scaleBy(x: CGFloat(breite) / groesse.width, y: -CGFloat(hoehe) / groesse.height)

        // Erhabene Platten zuerst, dann die Nischen darin
        for s in stuecke {
            guard case .platte(let hoehe, let radius) = s.teil.form, s.wand.width > 0.5, s.wand.height > 0.5 else { continue }
            let r = max(0, min(radius, s.wand.width / 2, s.wand.height / 2))
            ctx.setFillColor(gray: max(0, min(1, 0.5 + hoehe * 0.5)), alpha: 1)
            ctx.addPath(CGPath(roundedRect: s.wand, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
        }

        // Nischen: große zuerst, damit eine Taste in einer Mulde sichtbar bleibt
        let nischen = stuecke.filter { if case .nische = $0.teil.form { return true } else { return false } }
            .sorted { $0.wand.width * $0.wand.height > $1.wand.width * $1.wand.height }
        for s in nischen {
            guard case .nische(let tiefe, let radius) = s.teil.form, s.wand.width > 0.5, s.wand.height > 0.5 else { continue }
            let r = max(0, min(radius, s.wand.width / 2, s.wand.height / 2))
            ctx.setFillColor(gray: max(0, min(1, 0.5 + tiefe * 0.5)), alpha: 1)
            ctx.addPath(CGPath(roundedRect: s.wand, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
        }

        UIGraphicsPushContext(ctx)
        for s in stuecke {
            guard case .erhaben(let text, let g, let laufweite) = s.teil.form else { continue }
            let zeile = Reliefschrift.schrift(g).lineHeight
            Reliefschrift.satz(text, groesse: g, laufweite: laufweite)
                .draw(at: CGPoint(x: s.wand.minX, y: s.wand.minY + (s.wand.height - zeile) / 2))
        }
        UIGraphicsPopContext()
        return ctx
    }
}
