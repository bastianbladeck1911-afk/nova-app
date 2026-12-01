// Gestaltungsentwürfe für die native Nova-App (nur im Debug-Bau, Start mit „-Entwurf glas|atmosphaere|butler“).
// Beispieldaten, keine echten Termine: die Bilder entstehen bei GitHub im Simulator.
#if DEBUG
import SwiftUI

enum Entwurf: String {
    case glas, atmosphaere, butler, mischung

    static var aktiv: Entwurf? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-Entwurf"), i + 1 < a.count else { return nil }
        return Entwurf(rawValue: a[i + 1])
    }
}

struct DTermin: Identifiable {
    let id = UUID()
    let beginn: Double, dauer: Double          // Stunden, z. B. 10.5 = 10:30
    let titel: String
    let ort: String?
    let farbe: Color
    var zeit: String { Self.uhr(beginn) }
    var ende: String { Self.uhr(beginn + dauer) }
    static func uhr(_ h: Double) -> String { String(format: "%02d:%02d", Int(h), Int((h - Double(Int(h))) * 60 + 0.5)) }
}

struct DErinnerung: Identifiable {
    let id = UUID()
    let titel: String, wann: String
    let ueberfaellig: Bool
}

struct DMeldung: Identifiable {
    let id = UUID()
    let symbol: String, farbe: Color
    let titel: String, text: String
}

enum Demo {
    static let jetzt = 9.0 + 41.0 / 60.0
    static let termine = [
        DTermin(beginn: 10.5, dauer: 1, titel: "Zahnarzt Dr. Weber", ort: "Schwäbisch Gmünd", farbe: .orange),
        DTermin(beginn: 13, dauer: 1, titel: "Mittag mit Lena", ort: "Café am Markt", farbe: .teal),
        DTermin(beginn: 17, dauer: 0.75, titel: "Einkaufen", ort: nil, farbe: .green),
        DTermin(beginn: 19.5, dauer: 2, titel: "Bandprobe", ort: "Jugendhaus", farbe: .purple),
    ]
    static let erinnerungen = [
        DErinnerung(titel: "Sauerteig füttern", wann: "seit gestern", ueberfaellig: true),
        DErinnerung(titel: "Blumen gießen", wann: "Freitag", ueberfaellig: false),
        DErinnerung(titel: "Geschenk für Mama", wann: "Samstag", ueberfaellig: false),
    ]
    static let meldungen = [
        DMeldung(symbol: "car.fill", farbe: .orange, titel: "In 49 Min.: Zahnarzt", text: "Losfahren um 10:05 – 18 Min. Fahrt"),
        DMeldung(symbol: "leaf.fill", farbe: .green, titel: "Sauerteig wartet", text: "Seit gestern überfällig"),
    ]
}

@available(iOS 26.0, *)
struct EntwurfHuelle: View {
    let art: Entwurf

    var body: some View {
        TabView {
            Tab("Heute", systemImage: "sun.horizon.fill") { heute }
            Tab("Projekte", systemImage: "square.stack.fill") { Color.clear }
            Tab("Zuhause", systemImage: "house.fill") { Color.clear }
            Tab("Frag Nova", systemImage: "sparkle.magnifyingglass", role: .search) { Color.clear }
        }
        .tint(art == .butler ? Color(red: 0.93, green: 0.85, blue: 0.72) : .accentColor)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var heute: some View {
        switch art {
        case .glas: HeuteGlas()
        case .atmosphaere: HeuteAtmosphaere()
        case .butler: HeuteButler()
        case .mischung: HeuteMischung()
        }
    }
}
#endif
