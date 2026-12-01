// Bewegung wie in den ausgezeichneten Apps: Wetter im Himmel (Regen, Schnee, Sterne), Hereinschweben beim Scrollen.
// Bei „Bewegung reduzieren“ bleibt alles still.
import SwiftUI

/// Regen, Schnee oder funkelnde Sterne – passend zur Wetterlage und Tageszeit, sanft und leise.
struct Wetterteilchen: View {
    enum Art { case regen, schnee, sterne, keine }
    let art: Art
    @Environment(\.accessibilityReduceMotion) private var ruhig

    static func fuer(lage: String?, stunde h: Int) -> Art {
        let l = (lage ?? "").lowercased()
        if l.contains("schnee") { return .schnee }
        if l.contains("regen") || l.contains("schauer") || l.contains("niesel") || l.contains("gewitter") { return .regen }
        let klar = !(l.contains("bedeckt") || l.contains("nebel") || l.contains("bewölkt") || l.contains("wolkig"))
        if klar && (h >= 20 || h < 6) { return .sterne }
        return .keine
    }

    private func zufall(_ i: Int, _ k: Double) -> Double {
        let x = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    var body: some View {
        if art == .keine || ruhig { Color.clear } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { zeit in
                Canvas { ctx, groesse in
                    let t = zeit.date.timeIntervalSinceReferenceDate
                    switch art {
                    case .regen:
                        for i in 0..<110 {
                            let x0 = zufall(i, 1) * (groesse.width + 60) - 30
                            let tempo = 520 + zufall(i, 2) * 380
                            let laenge = 12 + zufall(i, 3) * 14
                            let y = (t * tempo + zufall(i, 4) * 2000).truncatingRemainder(dividingBy: groesse.height + 60) - 30
                            var p = Path()
                            p.move(to: CGPoint(x: x0 + y * 0.12, y: y))
                            p.addLine(to: CGPoint(x: x0 + (y + laenge) * 0.12, y: y + laenge))
                            ctx.stroke(p, with: .color(.white.opacity(0.12 + zufall(i, 5) * 0.18)), lineWidth: 1)
                        }
                    case .schnee:
                        for i in 0..<70 {
                            let tempo = 22 + zufall(i, 2) * 30
                            let y = (t * tempo + zufall(i, 4) * 2000).truncatingRemainder(dividingBy: groesse.height + 20) - 10
                            let x = zufall(i, 1) * groesse.width + sin(t * 0.8 + Double(i)) * 14
                            let r = 1.2 + zufall(i, 3) * 2.2
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.35 + zufall(i, 5) * 0.4)))
                        }
                    case .sterne:
                        for i in 0..<90 {
                            let x = zufall(i, 1) * groesse.width
                            let y = zufall(i, 2) * groesse.height * 0.55
                            let funkeln = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (0.6 + zufall(i, 3) * 1.6) + Double(i)))
                            let r = 0.6 + zufall(i, 4) * 1.1
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.15 + 0.55 * funkeln * zufall(i, 5))))
                        }
                    case .keine: break
                    }
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

extension View {
    /// Karten schweben beim Scrollen leicht herein (kleiner, blasser an den Rändern) – wie in Apples eigenen Apps.
    func einschweben() -> some View {
        scrollTransition(.interactive, axis: .vertical) { inhalt, phase in
            inhalt
                .scaleEffect(phase.isIdentity ? 1 : 0.95, anchor: phase.value < 0 ? .bottom : .top)
                .opacity(phase.isIdentity ? 1 : 0.55)
                .offset(y: phase.value * 8)
        }
    }
}
