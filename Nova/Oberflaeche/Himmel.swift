// Der Himmel hinter Nova: färbt sich nach Tageszeit und Wetter und „atmet“ langsam.
import SwiftUI

struct Lagefarben {
    var oben: [Color]      // drei Farben je Reihe
    var mitte: [Color]
    var unten: [Color]

    static func fuer(stunde h: Int, lage: String?) -> Lagefarben {
        let l = (lage ?? "").lowercased()
        let grau = l.contains("bedeckt") || l.contains("nebel")
        let nass = l.contains("regen") || l.contains("niesel") || l.contains("schauer") || l.contains("gewitter") || l.contains("schnee")
        var f: Lagefarben
        switch h {
        case 5..<8:     // Morgendämmerung: kühles Blau, warmer Horizont
            f = .init(oben: [.rgb(0.10, 0.12, 0.24), .rgb(0.16, 0.19, 0.34), .rgb(0.12, 0.14, 0.27)],
                      mitte: [.rgb(0.34, 0.33, 0.48), .rgb(0.48, 0.42, 0.52), .rgb(0.36, 0.33, 0.48)],
                      unten: [.rgb(0.74, 0.50, 0.40), .rgb(0.86, 0.60, 0.44), .rgb(0.62, 0.44, 0.42)])
        case 8..<17:    // Tag: klares Blau
            f = .init(oben: [.rgb(0.10, 0.30, 0.62), .rgb(0.14, 0.38, 0.72), .rgb(0.10, 0.32, 0.64)],
                      mitte: [.rgb(0.28, 0.52, 0.80), .rgb(0.40, 0.62, 0.86), .rgb(0.30, 0.54, 0.80)],
                      unten: [.rgb(0.52, 0.70, 0.88), .rgb(0.62, 0.78, 0.92), .rgb(0.50, 0.68, 0.86)])
        case 17..<20:   // Abend: Violett und Glut
            f = .init(oben: [.rgb(0.14, 0.10, 0.28), .rgb(0.22, 0.14, 0.38), .rgb(0.16, 0.10, 0.30)],
                      mitte: [.rgb(0.46, 0.22, 0.46), .rgb(0.62, 0.30, 0.44), .rgb(0.48, 0.24, 0.46)],
                      unten: [.rgb(0.86, 0.44, 0.32), .rgb(0.96, 0.56, 0.34), .rgb(0.80, 0.40, 0.36)])
        default:        // Nacht: tiefes Blau, kaum Licht
            f = .init(oben: [.rgb(0.03, 0.04, 0.10), .rgb(0.05, 0.06, 0.14), .rgb(0.03, 0.04, 0.11)],
                      mitte: [.rgb(0.07, 0.09, 0.20), .rgb(0.10, 0.12, 0.26), .rgb(0.07, 0.09, 0.21)],
                      unten: [.rgb(0.10, 0.12, 0.26), .rgb(0.16, 0.16, 0.32), .rgb(0.10, 0.12, 0.26)])
        }
        if grau || nass { f = f.entsaettigt(nass ? 0.75 : 0.55, dunkler: nass ? 0.22 : 0.08) }
        return f
    }

    private func entsaettigt(_ a: Double, dunkler d: Double) -> Lagefarben {
        func m(_ c: Color) -> Color {
            let u = UIColor(c); var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0
            u.getRed(&r, green: &g, blue: &b, alpha: &al)
            let y = 0.3 * r + 0.59 * g + 0.11 * b
            let k = 1 - d
            return .rgb((r + (y - r) * a) * k, (g + (y - g) * a) * k, ((b + (y - b) * a) * k) + 0.03)
        }
        return .init(oben: oben.map(m), mitte: mitte.map(m), unten: unten.map(m))
    }
}

extension Color {
    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
}

struct Himmel: View {
    var lage: String?
    var gedimmt = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        let f = Lagefarben.fuer(stunde: Calendar.current.component(.hour, from: Zeit.jetzt()), lage: lage)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: ruhig)) { zeit in
            let t = ruhig ? 0 : zeit.date.timeIntervalSinceReferenceDate
            let a = Float(sin(t / 7) * 0.08), b = Float(cos(t / 9) * 0.07)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45 + b], [0.5 + a, 0.5 - b], [1, 0.4 - a],
                [0, 1], [0.5 - a, 1], [1, 1],
            ], colors: f.oben + f.mitte + f.unten)
        }
        .overlay { Wetterteilchen(art: Wetterteilchen.fuer(lage: lage, stunde: Calendar.current.component(.hour, from: Zeit.jetzt()))) }
        .overlay { if gedimmt { Color.black.opacity(0.35) } }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.2), value: lage)
    }
}
