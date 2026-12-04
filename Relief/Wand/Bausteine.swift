import SwiftUI
import UIKit

/// ERHABEN = die Hauptsache eines Bereichs, nur zum Lesen. Im Layout unsichtbar (gibt Lage und Größe vor),
/// gezeichnet wird die Schrift als Relief in der Wand. So groß wie gewünscht, aber nie breiter als der Platz.
struct Erhaben: View {
    let text: String
    var groesse: CGFloat
    var laufweite: CGFloat = 0
    /// Höhe im Layout bei voller Größe (im Entwurf kleiner als die Schrift, damit sie dicht steht)
    var hoehe: CGFloat? = nil
    var platz: CGFloat = .infinity
    var licht: Licht? = nil

    var body: some View {
        let voll = Reliefschrift.breite(text, groesse: groesse, laufweite: laufweite)
        let f = voll > platz && platz > 0 ? platz / voll : 1
        let g = (groesse * f).rounded(.down)
        let k = g / groesse
        Color.clear
            .frame(width: Reliefschrift.breite(text, groesse: g, laufweite: laufweite * k), height: (hoehe ?? groesse) * k)
            .wandTeil(WandTeil(form: .erhaben(text: text, groesse: g, laufweite: laufweite * k), licht: licht))
            .accessibilityElement()
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Kopf eines Bereichs: links der Name wie in der Leiste, rechts der Stand in einem Satz.
struct Kopf: View {
    let name: String
    var stand: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(Schrift.titel).kerning(-0.44).foregroundStyle(Farbe.tinte)
            Spacer(minLength: 0)
            Text(stand).font(Schrift.neben).foregroundStyle(Farbe.tinte2).lineLimit(1)
        }
        .frame(height: 30)
    }
}

/// FUGE = neuer Abschnitt. Etikett links, Stand rechts; mit Pfeil öffnet er Näheres.
struct Abschnitt: View {
    let titel: String
    var stand: String = ""
    var pfeil = false
    var ruft = false
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 2).nische(tiefe: Tiefe.fuge, radius: 1)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(titel.uppercased()).font(Schrift.etikett).kerning(1.08).foregroundStyle(ruft ? Farbe.akzent : Farbe.tinte)
                Spacer(minLength: 12)
                Text(stand).font(Schrift.neben).foregroundStyle(Farbe.tinte2).lineLimit(1)
                if pfeil { Pfeil() }
            }
            .padding(.top, 10)
            .padding(.bottom, 3)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }
}

/// PFEIL = öffnet Näheres.
struct Pfeil: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Farbe.tinte3)
            .padding(.leading, 6)
            .accessibilityHidden(true)
    }
}

/// Nova spricht: oranger Strich links, überall.
struct NovaSatz: View {
    let text: String
    /// Verweise „[Name](Adresse)“ erscheinen als antippbarer Name; Zeilenumbrüche bleiben
    private var satz: AttributedString {
        guard var s = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        // Antworten können aus Webrecherchen stammen: nur Webseiten sind antippbar, nie Anruf, Kurzbefehl oder andere Apps
        for lauf in s.runs where lauf.link != nil && lauf.link?.scheme?.lowercased() != "https" { s[lauf.range].link = nil }
        return s
    }
    var body: some View {
        Text(satz)
            .tint(Farbe.akzent)
            .font(Schrift.lesen)
            .lineSpacing(2.5)
            .foregroundStyle(Farbe.tinte)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 13)
            .overlay(alignment: .leading) { Farbe.akzent.frame(width: 2.5) }
            .accessibilityLabel(Text("Nova: " + String(satz.characters)))
    }
}

/// HAKEN = erledigt; mit Nische drumherum kann man ihn selbst setzen.
struct Haken: View {
    var voll: Bool
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(Farbe.tinte)
            .opacity(voll ? 0.9 : 0)
            .frame(width: 26, height: 26)
            .nische(radius: 13)
    }
}

/// Pille: eine Aktion als Nische.
struct Pille: View {
    let text: String
    var an = false
    var licht: Licht? = nil
    var body: some View {
        Text(text)
            .font(Schrift.taste)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(an ? Farbe.tinte : Farbe.tinte2)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .nische(radius: 22, licht: licht)
            .contentShape(Capsule())
    }
}

/// Leises Klopfen in der Hand, wenn man die Wand berührt.
enum Klopfen {
    static func an() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7) }
    static func aus() { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.8) }
    static func reiter() { UISelectionFeedbackGenerator().selectionChanged() }
}

/// Runterziehen zum Aktualisieren, nur wo es etwas zu holen gibt.
private struct Nachladen: ViewModifier {
    let tun: (() async -> Void)?
    @ViewBuilder func body(content: Content) -> some View {
        if let tun {
            content.refreshable {
                await tun()
                Klopfen.reiter()
            }
        } else {
            content
        }
    }
}

/// Ein blätternder Bereich: der Inhalt gleitet mit der Wand hinter Sturz und Sockel.
struct Bereich<Inhalt: View>: View {
    let lage: Wandlage
    /// Gesetzt: der Bereich steht am Ende und läuft mit, sobald sich dieser Wert ändert (Chat)
    var anker: String? = nil
    /// Gesetzt: Runterziehen lädt neu
    var neuLaden: (() async -> Void)? = nil
    @ViewBuilder var inhalt: (_ spalte: CGFloat) -> Inhalt
    @State private var geblaettert = false
    /// Oberer Einzug in Ruhe. Der Ladekreis vergrößert ihn und schiebt den Inhalt nach unten – das muss die Wand mitgehen.
    @State private var ruheEinzug = CGFloat.infinity

    /// Erst wenn die neuen Zeilen ihren Platz haben, ans Ende rollen
    private func zumEnde(_ rolle: ScrollViewProxy, weich: Bool) {
        guard anker != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(weich ? .easeOut(duration: 0.25) : nil) { rolle.scrollTo("ende", anchor: .bottom) }
        }
    }

    var body: some View {
        GeometryReader { g in
            let spalte = max(0, min(g.size.width - 44, 600))
            ScrollViewReader { rolle in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    inhalt(spalte)
                    Color.clear.frame(height: 1).id("ende")
                }
                    .frame(width: spalte, alignment: .leading)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                    .frame(minHeight: g.size.height, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .background(GeometryReader { i in
                        Color.clear.preference(key: WandMeldungKey.self, value: WandMeldung(inhaltHoehe: i.size.height))
                    })
                    .coordinateSpace(.named(WandRaum.inhalt.rawValue))
                    .environment(\.wandRaum, .inhalt)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(neuLaden == nil ? .basedOnSize : .always)     // auch kurze Seiten müssen sich ziehen lassen
            .modifier(Nachladen(tun: neuLaden))
            .onScrollGeometryChange(for: CGPoint.self, of: { CGPoint(x: $0.contentInsets.top, y: $0.contentOffset.y) }) { alt, jetzt in
                let ruhe = min(ruheEinzug, alt.x, jetzt.x)
                if ruhe != ruheEinzug { ruheEinzug = ruhe }
                let neu = jetzt.y + ruhe
                lage.rolle(neu)
                if (neu > 2) != geblaettert { geblaettert = neu > 2 }
            }
            // Unter dem Sturz taucht die Schrift weich weg – passend zur Wand, die dort in glatten Putz übergeht
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(geblaettert ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
                    Color.black
                }
            }
            .background(GeometryReader { a in
                Color.clear.preference(key: WandMeldungKey.self, value: WandMeldung(ausschnitt: a.frame(in: .global)))
            })
            .onAppear {
                lage.rolle(0)
                zumEnde(rolle, weich: false)
            }
            .onChange(of: anker) { zumEnde(rolle, weich: true) }
            .onChange(of: g.size.height) { zumEnde(rolle, weich: true) }      // Tastatur auf oder zu
            }
        }
    }
}
