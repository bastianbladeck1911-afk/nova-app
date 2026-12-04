import SwiftUI
import UIKit

/// Die vier Wandregeln aus dem Entwurf „Relief“ – überall gleich:
/// ERHABEN = Hauptsache eines Bereichs, nur zum Lesen · NISCHE = Taste · LICHT = an, läuft, gewählt · FLACH = Text.
/// Lichtfarben: Lampenfarbe = Lampe · Blau = Nova arbeitet · Orange = Nova hört zu oder braucht dich · Weiß = hier bist du.
enum Tiefe {
    static let taste: CGFloat = -0.8     // Kachel, Pille, Kreis zum Abhaken, Leiste
    static let rille: CGFloat = -0.6     // Fortschritt
    static let fuge: CGFloat = -0.3      // neuer Abschnitt
}

enum Farbe {
    private static func paar(_ hell: UIColor, _ dunkel: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dunkel : hell })
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }
    /// Putz ohne Licht – nur als Untergrund, bis die Wand gezeichnet ist
    static let wand = paar(rgb(220, 216, 208), rgb(27, 26, 25))
    static let tinte = paar(rgb(27, 25, 21), rgb(241, 236, 228))
    static let tinte2 = paar(rgb(27, 25, 21, 0.68), rgb(241, 236, 228, 0.68))
    static let tinte3 = paar(rgb(27, 25, 21, 0.48), rgb(241, 236, 228, 0.44))
    /// Schrift auf einer leuchtenden Lampenkachel
    static let anTinte = Color(rgb(26, 20, 12))
    /// Mulde auf einer Scheibe vor der Wand (Detailblatt): dunkel = aus
    static let mulde = paar(rgb(60, 48, 34, 0.11), rgb(0, 0, 0, 0.36))
    /// Orange: Nova spricht, hört zu oder braucht dich
    static let akzent = paar(rgb(196, 56, 15), rgb(255, 122, 77))
    /// Blau: Nova arbeitet
    static let blau = paar(rgb(29, 95, 216), rgb(127, 176, 255))
}

/// Schriftgrößen des Entwurfs: 12 Etikett · 14 Nebensache · 15 Taste · 16 Zeile · 17 Lesetext · 22 Titel · 28 Hauptsache
/// Sie folgen der Textgröße aus den iOS-Einstellungen, gedeckelt, damit die Wand ihr Maß behält.
/// Erhabene Schrift, Zeichen und die Leiste bleiben fest.
enum Schrift {
    static var faktor: CGFloat { min(1.3, max(0.9, UIFontMetrics.default.scaledValue(for: 100) / 100)) }
    static func s(_ groesse: CGFloat, _ gewicht: Font.Weight) -> Font { .system(size: groesse * faktor, weight: gewicht) }
    static var etikett: Font { s(12, .heavy) }
    static var neben: Font { s(14, .medium) }
    static var taste: Font { s(15, .bold) }
    static var zeile: Font { s(16, .semibold) }
    static var lesen: Font { s(17, .medium) }
    static var titel: Font { s(22, .heavy) }
    static var haupt: Font { s(28, .heavy) }
}

/// Lichtfarben je nach hell/dunkel (im Entwurf: farbton())
struct Lichtfarben {
    let dunkel: Bool
    var weiss: SIMD3<Float> { dunkel ? [1, 0.86, 0.7] : [1, 0.96, 0.9] }
    var blau: SIMD3<Float> { dunkel ? [0.42, 0.66, 1] : [0.2, 0.46, 1] }
    var ruf: SIMD3<Float> { dunkel ? [1, 0.42, 0.22] : [0.9, 0.3, 0.12] }
    /// Farbe, in der eine Nische glimmt
    func glimm(_ c: SIMD3<Float>) -> SIMD3<Float> {
        if dunkel { return c * 0.92 }
        let l = c.x * 0.3 + c.y * 0.55 + c.z * 0.15
        let d = SIMD3<Float>(repeating: l) + (c - SIMD3<Float>(repeating: l)) * 1.25
        let m = max(d.x, d.y, d.z, 0.01)
        return SIMD3<Float>(max(0, d.x / m), max(0, d.y / m), max(0, d.z / m)) * 1.02
    }
    /// Farbe, mit der eine Lampe die Wand um sich beleuchtet
    func schein(_ c: SIMD3<Float>) -> SIMD3<Float> {
        dunkel ? c * 1.7 : SIMD3<Float>((c.x - 0.5) * 0.9, (c.y - 0.66) * 0.9, (c.z - 0.86) * 0.9)
    }
}

/// Tageslicht auf der Wand: Richtung nach Uhrzeit, abends flacher und wärmer (im Entwurf: tageslicht())
struct Tageslicht {
    var richtung: SIMD3<Float>
    var alb: SIMD3<Float>
    var amb: SIMD3<Float>
    var key: SIMD3<Float>
    var hoch: Float
    var tiefD: Float

    init(minuten: Int, dunkel: Bool) {
        let std = Float(minuten) / 60
        let tag = std > 7.5 && std < 17
        let lauf: Float = tag ? max(-1, min(1, (std - 12.5) / 5)) : -0.55
        var kd = SIMD3<Float>(sin(lauf * 1.05) * 0.78 - 0.14, -0.6, 0.44 + 0.18 * (1 - abs(lauf)))
        kd = kd / (kd * kd).sum().squareRoot()
        richtung = kd
        if dunkel {
            alb = [0.37, 0.36, 0.35]; amb = [0.17, 0.18, 0.21]; key = [0.30, 0.31, 0.36]; hoch = 0.55; tiefD = 0.10
        } else {
            alb = [0.95, 0.935, 0.905]; amb = [0.46, 0.475, 0.52]
            key = tag ? [0.84 + 0.08 * abs(lauf), 0.80, 0.74 - 0.1 * abs(lauf)] : [0.80, 0.785, 0.77]
            hoch = -0.52; tiefD = 0.2
        }
    }
}
