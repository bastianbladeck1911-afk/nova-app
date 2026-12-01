// Zuhause: wie Apples Home-App – Szenen oben, darunter die Räume mit Kacheln. Was an ist, leuchtet.
// Antippen schaltet, lange drücken öffnet die Details. Gesperrte Geräte (Nova-Server) lassen sich nicht schalten.
import SwiftUI
import HomeKit

struct ZuhauseAnsicht: View {
    @StateObject private var haus = Haus.shared
    @State private var detail: HMAccessory?
    @State private var getippt = 0
    private let spalten = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let h = haus.heim {
                        if !h.actionSets.filter({ $0.actionSetType == HMActionSetTypeUserDefined || !$0.actions.isEmpty }).isEmpty { szenen(h) }
                        ForEach(raeume(h), id: \.uniqueIdentifier) { r in
                            let geraete = r.accessories.filter { $0.category.categoryType != HMAccessoryCategoryTypeBridge }
                            if !geraete.isEmpty {
                                Abschnitt(r.name == h.roomForEntireHome().name ? "Weitere Geräte" : r.name)
                                LazyVGrid(columns: spalten, spacing: 12) {
                                    ForEach(geraete, id: \.uniqueIdentifier) { a in kachel(a) }
                                }
                            }
                        }
                    } else if haus.bereit {
                        ContentUnavailableView("Kein Zuhause gefunden", systemImage: "house",
                                               description: Text("Nova zeigt dein Zuhause aus Apple Home. Erlaube den Zugriff unter Einstellungen › Zugriff › Home."))
                            .padding(.top, 60)
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .id(haus.takt)                                // neu zeichnen, wenn sich ein Wert ändert
            }
            .scrollIndicators(.hidden)
            .wischWechsel(links: .projekte, rechts: .heute)
            .background { ProjektGrund() }
            .navigationTitle(haus.heim?.name ?? "Zuhause")
            .sheet(item: Binding(get: { detail.map(GeraetZiel.init) }, set: { detail = $0?.geraet })) { z in GeraetBlatt(geraet: z.geraet) }
            .sensoryFeedback(.impact(weight: .light), trigger: getippt)
            .onAppear { haus.starte() }
            .refreshable { haus.starte(); haus.takt += 1 }
        }
        .foregroundStyle(.white)
    }

    private func raeume(_ h: HMHome) -> [HMRoom] { h.rooms + [h.roomForEntireHome()] }

    private func szenen(_ h: HMHome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Abschnitt("Szenen")
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(h.actionSets, id: \.uniqueIdentifier) { s in
                        let zu = haus.szeneGesperrt(s)
                        Button { getippt += 1; haus.fuehreAus(s) } label: {
                            Label(s.name, systemImage: zu ? "lock.fill" : "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 12)
                                .glassEffect(.regular.interactive(), in: .capsule)
                                .opacity(zu ? 0.5 : 1)
                        }
                        .buttonStyle(.plain).disabled(zu)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func kachel(_ a: HMAccessory) -> some View {
        let an = haus.istAn(a) == true
        let zu = haus.istGesperrt(a)
        let farbe = Haus.farbe(a)
        return Button { getippt += 1; haus.schalte(a) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: Haus.symbol(a))
                        .font(.title2)
                        .foregroundStyle(an ? farbe : .white.opacity(0.85))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(an ? farbe.opacity(0.22) : .white.opacity(0.12)))
                    Spacer()
                    if zu { Image(systemName: "lock.fill").font(.caption).foregroundStyle(an ? Color.black.opacity(0.5) : .white.opacity(0.6)) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(zu ? "Gesperrt" : haus.zustand(a)).font(.footnote).lineLimit(1)
                        .foregroundStyle(an ? Color.black.opacity(0.55) : .white.opacity(0.6))
                }
            }
            .foregroundStyle(an ? Color.black : .white)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .background { if an { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.92)) } }
            .glassEffect(an ? .identity : .regular.interactive(), in: .rect(cornerRadius: 22))
            .opacity(a.isReachable ? 1 : 0.55)
            .animation(.smooth(duration: 0.25), value: an)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { detail = a } label: { Label("Details", systemImage: "slider.horizontal.3") }
            Button { haus.schalteSperre(a) } label: {
                Label(haus.gesperrt.contains(a.uniqueIdentifier) ? "Sperre aufheben" : "Für Nova sperren", systemImage: "lock")
            }
        }
        .accessibilityLabel("\(a.name), \(zu ? "gesperrt" : haus.zustand(a))")
    }
}

struct GeraetZiel: Identifiable { let geraet: HMAccessory; var id: UUID { geraet.uniqueIdentifier } }

/// Details eines Geräts: Ein/Aus, Helligkeit, Wunschtemperatur, Rollo-Stand.
struct GeraetBlatt: View {
    let geraet: HMAccessory
    @ObservedObject private var haus = Haus.shared
    @Environment(\.dismiss) private var zu
    @State private var hell: Double = 0
    @State private var temp: Double = 21
    @State private var pos: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: Haus.symbol(geraet)).font(.largeTitle).foregroundStyle(Haus.farbe(geraet))
                        VStack(alignment: .leading) {
                            Text(geraet.name).font(.headline)
                            Text(haus.istGesperrt(geraet) ? "Gesperrt – Nova schaltet dieses Gerät nie" : haus.zustand(geraet)).foregroundStyle(.secondary)
                        }
                    }
                }
                if !haus.istGesperrt(geraet) {
                    if haus.istAn(geraet) != nil {
                        Section { Toggle("Eingeschaltet", isOn: Binding(get: { haus.istAn(geraet) == true }, set: { _ in haus.schalte(geraet) })) }
                    }
                    if let c = haus.merkmal(geraet, HMCharacteristicTypeBrightness) {
                        Section("Helligkeit") {
                            Slider(value: $hell, in: 1...100, step: 1, onEditingChanged: { e in if !e { haus.setze(geraet, HMCharacteristicTypeBrightness, Int(hell)) } })
                                .onAppear { hell = (c.value as? NSNumber)?.doubleValue ?? 50 }
                        }
                    }
                    if let c = haus.merkmal(geraet, HMCharacteristicTypeTargetTemperature) {
                        Section("Wunschtemperatur") {
                            Stepper(temp.formatted(.number.precision(.fractionLength(1))) + " °C", value: $temp, in: 10...30, step: 0.5,
                                    onEditingChanged: { e in if !e { haus.setze(geraet, HMCharacteristicTypeTargetTemperature, temp) } })
                            .onAppear { temp = (c.value as? NSNumber)?.doubleValue ?? 21 }
                        }
                    }
                    if let c = haus.merkmal(geraet, HMCharacteristicTypeTargetPosition) {
                        Section("Öffnung") {
                            Slider(value: $pos, in: 0...100, step: 5, onEditingChanged: { e in if !e { haus.setze(geraet, HMCharacteristicTypeTargetPosition, Int(pos)) } })
                                .onAppear { pos = (c.value as? NSNumber)?.doubleValue ?? 0 }
                        }
                    }
                }
                Section {
                    LabeledContent("Raum", value: geraet.room?.name ?? "–")
                    LabeledContent("Erreichbar", value: geraet.isReachable ? "Ja" : "Nein")
                    if let h = geraet.manufacturer { LabeledContent("Hersteller", value: h) }
                }
            }
            .navigationTitle(geraet.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
