import SwiftUI

/// Ein Stück Wand: erhabene Schrift, eine Nische oder nur der Ort für ein Licht.
struct WandTeil: Equatable {
    enum Form: Equatable {
        case nische(tiefe: CGFloat, radius: CGFloat)
        case erhaben(text: String, groesse: CGFloat, laufweite: CGFloat)
        /// Erhabene Fläche: aus der Wand geprägt wie die große Schrift (z. B. die Leiste)
        case platte(hoehe: CGFloat, radius: CGFloat)
        case ohne
    }
    var form: Form
    var licht: Licht? = nil
}

/// LICHT = an, läuft, gewählt. Jede Art steht für genau eine Bedeutung.
enum Licht: Equatable {
    /// Weiß, schräg unter erhabener Schrift: hier bist du
    case streif(Streiflicht)
    /// Lampenfarbe: diese Lampe ist an (hell 0…1)
    case lampe(id: String, farbe: SIMD3<Float>, hell: Float, an: Bool, radius: Float)
    /// Blau: Nova arbeitet · Orange: Nova braucht dich. Füllt die Rille bis zum Anteil.
    case balken(id: String, anteil: Float, ruft: Bool, an: Bool)
    /// Weiß in einer Pille: diese Auswahl gilt gerade
    case gewaehlt(id: String, an: Bool, radius: Float? = nil)
    /// Weiß in der Leiste: hier bist du. Gleitet zum gewählten Reiter.
    case reiter
    /// Orange: Sprechtaste. Beim Zuhören wird das Licht mit der Stimme heller.
    case sprechtaste(pegel: Float, hoert: Bool)
    /// Orange in einer Antwort-Pille: Nova braucht dich
    case ruf(id: String)
}

struct Streiflicht: Equatable {
    var schluessel: String
    var seite: Float        // Versatz zur Mitte in halben Breiten
    var unten: Float        // Punkte unter der Unterkante
    var z: Float
    var dunkel: Float
    var hell: Float
    var weite: Float
    var auftakt = false     // fährt beim Start von links herein

    static let held = Streiflicht(schluessel: "held", seite: -0.55, unten: 26, z: 46, dunkel: 1.5, hell: 0.3, weite: 210, auftakt: true)
    static let titel = Streiflicht(schluessel: "titel", seite: -0.2, unten: 18, z: 36, dunkel: 1.2, hell: 0.28, weite: 150)
    static let wort = Streiflicht(schluessel: "wort", seite: -0.3, unten: 18, z: 64, dunkel: 1.5, hell: 0.2, weite: 210)
    static let zahl = Streiflicht(schluessel: "zahl", seite: -0.5, unten: 24, z: 44, dunkel: 1.4, hell: 0.3, weite: 200)
}

/// Ein Wandteil mit seinem Ort. `fest` = steht auf dem Bildschirm (Leiste), sonst gleitet es mit dem Inhalt.
struct GelegtesTeil: Equatable {
    var teil: WandTeil
    var rect: CGRect
    var fest: Bool
}

/// Was die Ansichten der Wand melden.
struct WandMeldung: Equatable {
    var teile: [GelegtesTeil] = []
    /// Sichtbarer Ausschnitt des blätternden Inhalts, in Fensterkoordinaten
    var ausschnitt: CGRect? = nil
    var inhaltHoehe: CGFloat? = nil
}

struct WandMeldungKey: PreferenceKey {
    static let defaultValue = WandMeldung()
    static func reduce(value: inout WandMeldung, nextValue: () -> WandMeldung) {
        let n = nextValue()
        value.teile.append(contentsOf: n.teile)
        if let a = n.ausschnitt { value.ausschnitt = a }
        if let h = n.inhaltHoehe { value.inhaltHoehe = h }
    }
}

enum WandRaum: String { case fenster, inhalt }

private struct WandRaumKey: EnvironmentKey { static let defaultValue = WandRaum.fenster }
extension EnvironmentValues {
    var wandRaum: WandRaum {
        get { self[WandRaumKey.self] }
        set { self[WandRaumKey.self] = newValue }
    }
}

private struct WandTeilMelder: ViewModifier {
    @Environment(\.wandRaum) private var raum
    let teil: WandTeil
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear.preference(key: WandMeldungKey.self, value: WandMeldung(teile: [
                GelegtesTeil(teil: teil,
                             rect: raum == .inhalt ? g.frame(in: .named(WandRaum.inhalt.rawValue)) : g.frame(in: .global),
                             fest: raum == .fenster)
            ]))
        })
    }
}

extension View {
    func wandTeil(_ teil: WandTeil) -> some View { modifier(WandTeilMelder(teil: teil)) }
    /// NISCHE = Taste: in die Wand eingelassen, kann man antippen.
    func nische(tiefe: CGFloat = Tiefe.taste, radius: CGFloat, licht: Licht? = nil) -> some View {
        wandTeil(WandTeil(form: .nische(tiefe: tiefe, radius: radius), licht: licht))
    }
    /// Aus der Wand geprägte Fläche.
    func platte(hoehe: CGFloat = 0.5, radius: CGFloat) -> some View {
        wandTeil(WandTeil(form: .platte(hoehe: hoehe, radius: radius)))
    }
    /// Nur ein Licht an dieser Stelle, ohne die Wand zu formen.
    func wandLicht(_ licht: Licht) -> some View { wandTeil(WandTeil(form: .ohne, licht: licht)) }
}

/// Die fertige Beschreibung für den Zeichner: alles in Wandkoordinaten (Punkte).
/// Aufbau von oben nach unten: Sturz · Inhalt (so hoch er ist) · Lücke · Sockel mit Leiste.
struct WandSzene: Equatable {
    struct Stueck: Equatable {
        var teil: WandTeil
        var wand: CGRect        // Ort in der gebackenen Wand
        var schirm: CGRect      // Ort auf dem Bildschirm (Inhalt: ohne Blättern)
        var gleitet: Bool
    }
    static let luecke: CGFloat = 160

    var groesse: CGSize
    var stuecke: [Stueck]
    var oben: CGFloat           // Unterkante des Sturzes
    var naht: CGFloat           // Oberkante des Sockels
    var sockel: CGFloat         // Beginn des Sockels in der Wand
    var wandHoehe: CGFloat
    var rollMax: CGFloat
    var dunkel: Bool
    var minuten: Int
    var ruhig: Bool

    init(groesse: CGSize, ursprung: CGPoint, meldung: WandMeldung, dunkel: Bool, minuten: Int, ruhig: Bool) {
        self.groesse = groesse
        self.dunkel = dunkel
        self.minuten = minuten
        self.ruhig = ruhig
        var a = meldung.ausschnitt?.offsetBy(dx: -ursprung.x, dy: -ursprung.y) ?? CGRect(origin: .zero, size: groesse)
        if a.height <= 0 { a = CGRect(origin: .zero, size: groesse) }
        let hoehe = max(meldung.inhaltHoehe ?? 0, a.height)
        let oben = a.minY, naht = a.maxY
        let sockel = oben + hoehe + WandSzene.luecke
        self.oben = oben
        self.naht = naht
        self.sockel = sockel
        self.rollMax = hoehe - a.height
        self.wandHoehe = sockel + max(0, groesse.height - naht)
        self.stuecke = meldung.teile.map { (t: GelegtesTeil) -> Stueck in
            if t.fest {
                let s = t.rect.offsetBy(dx: -ursprung.x, dy: -ursprung.y)
                return Stueck(teil: t.teil, wand: s.midY >= naht ? s.offsetBy(dx: 0, dy: sockel - naht) : s, schirm: s, gleitet: false)
            }
            let s = t.rect.offsetBy(dx: a.minX, dy: oben)
            return Stueck(teil: t.teil, wand: s, schirm: s, gleitet: true)
        }
    }
}

/// Blätterstand: kommt direkt vom Rollbereich zum Zeichner, ohne dass SwiftUI neu aufbaut.
final class Wandlage {
    var rollen: CGFloat = 0
    /// Zuletzt wurde auf einer Lampe seitlich gezogen (gedimmt): solange wechselt Wischen nicht den Bereich
    var gedimmt = Date.distantPast
    /// Zuletzt hat sich der Blätterstand bewegt
    var gerollt = Date.distantPast
    /// Blättert gerade oder eben noch: eine Berührung gilt dann dem Blättern, nicht den Lampen
    var blaettert: Bool { Date().timeIntervalSince(gerollt) < 0.35 }
    /// Zuletzt wurde seitlich über die Wand gewischt: Tasten unter dem Finger lösen dann nicht aus
    var gewischt = Date.distantPast
    var wischt: Bool { Date().timeIntervalSince(gewischt) < 0.8 }
    var beiAenderung: (() -> Void)?
    func rolle(_ wert: CGFloat) {
        guard wert != rollen else { return }
        rollen = wert
        gerollt = Date()
        beiAenderung?()
    }
}
