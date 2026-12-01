// Zuhause im Design von Apple Home – mit deinen Geräten aus Home Assistant.
// Je Raum: Szenen als Knöpfe, darunter Kacheln. Was an ist, leuchtet. Antippen schaltet, lange drücken öffnet Details.
import SwiftUI

struct ZuhauseAnsicht: View {
    @StateObject private var haus = Haus.shared
    @State private var detail: HausGeraet?
    @State private var getippt = 0
    private let spalten = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let f = haus.fehler, haus.daten == nil {
                        ContentUnavailableView("Zuhause nicht erreichbar", systemImage: "house.slash", description: Text(f)).padding(.top, 60)
                    } else if let d = haus.daten {
                        let allgemein = d.szenen.filter { $0.raum.isEmpty }
                        if !allgemein.isEmpty { szenenLeiste(allgemein).padding(.top, 2) }
                        ForEach(d.raeume) { r in raum(r, szenen: d.szenen.filter { $0.raum == r.name }) }
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .wischWechsel(links: .projekte, rechts: .heute)
            .background { ProjektGrund() }
            .navigationTitle("Zuhause")
            .refreshable { await haus.lade() }
            .sheet(item: $detail) { g in GeraetBlatt(geraetID: g.id) }
            .sensoryFeedback(.impact(weight: .light), trigger: getippt)
            .task {                                           // solange sichtbar: alle 3 Sekunden auffrischen
                while !Task.isCancelled { await haus.lade(); try? await Task.sleep(nanoseconds: 3_000_000_000) }
            }
            .overlay(alignment: .bottom) {
                if let f = haus.fehler, haus.daten != nil {
                    Text(f).font(.footnote).padding(10).glassEffect(.regular.tint(.orange.opacity(0.3)), in: .capsule).padding(.bottom, 90)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func raum(_ r: HausRaum, szenen: [HausSzene]) -> some View {
        let gruppe = r.geraete.first { $0.gruppe && $0.art == "light" }
        let einzeln = r.geraete.filter { !($0.gruppe && $0.art == "light") }
        let an = einzeln.filter { $0.art == "light" && $0.an }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.name).font(.title3.weight(.semibold))
                    if an > 0 { Text(an == 1 ? "1 Licht an" : "\(an) Lichter an").font(.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer()
                if let g = gruppe, g.schaltbar {                // ganzer Raum an/aus – wie in Apple Home
                    Button { getippt += 1; haus.schalte(g) } label: {
                        Image(systemName: g.an ? "lightbulb.fill" : "lightbulb")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(g.an ? Color.yellow : .white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(g.an ? Color.white.opacity(0.9) : .white.opacity(0.14)))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(g.an ? "\(r.name): alle Lichter aus" : "\(r.name): alle Lichter an")
                }
            }
            .padding(.horizontal, 4).padding(.top, 18)
            if !szenen.isEmpty { szenenLeiste(szenen) }
            LazyVGrid(columns: spalten, spacing: 10) {
                ForEach(einzeln) { g in kachel(g) }
            }
        }
    }

    private func szenenLeiste(_ s: [HausSzene]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(s) { x in
                    Button { getippt += 1; haus.szene(x) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(.yellow)
                            Text(x.name).font(.footnote.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in                  // beim Scrollen der Szenen nie die Seite wechseln
            if phase != .idle { Zeitleiste.wirdGezogen = true }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Zeitleiste.wirdGezogen = false } }
        }
    }

    /// Kompakte Kachel wie in Apple Home: Symbol links, Name und Zustand rechts. An = hell.
    private func kachel(_ g: HausGeraet) -> some View {
        let hell = g.leuchtet
        return Button { if g.schaltbar { getippt += 1; haus.schalte(g) } else { detail = g } } label: {
            HStack(spacing: 10) {
                Image(systemName: g.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(hell ? g.farbe : .white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(hell ? g.farbe.opacity(0.22) : .white.opacity(0.12)))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(g.zustandText).font(.caption).lineLimit(1)
                        .foregroundStyle(hell ? Color.black.opacity(0.55) : .white.opacity(0.6))
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if g.gesperrt { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.white.opacity(0.6)) }
            }
            .foregroundStyle(hell ? Color.black : .white)
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background { if hell { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.93)) } }
            .glassEffect(hell ? .identity : .regular.interactive(), in: .rect(cornerRadius: 18))
            .opacity(g.erreichbar ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { detail = g } label: { Label("Details", systemImage: "slider.horizontal.3") }
            if g.schaltbar { Button { haus.schalte(g) } label: { Label(g.an ? "Ausschalten" : "Einschalten", systemImage: "power") } }
        }
        .accessibilityLabel("\(g.name), \(g.zustandText)")
    }
}

/// Details eines Geräts (immer der aktuelle Stand vom Server): Ein/Aus und Helligkeit.
struct GeraetBlatt: View {
    let geraetID: String
    @ObservedObject private var haus = Haus.shared
    @Environment(\.dismiss) private var zu
    @State private var hell: Double = 50

    private var g: HausGeraet? { haus.daten?.raeume.flatMap(\.geraete).first { $0.id == geraetID } }

    var body: some View {
        NavigationStack {
            Form {
                if let g {
                    Section {
                        HStack(spacing: 14) {
                            Image(systemName: g.symbol).font(.largeTitle).foregroundStyle(g.farbe)
                            VStack(alignment: .leading) { Text(g.name).font(.headline); Text(g.zustandText).foregroundStyle(.secondary) }
                        }
                    }
                    if g.schaltbar {
                        Section { Toggle("Eingeschaltet", isOn: Binding(get: { g.an }, set: { _ in haus.schalte(g) })) }
                        if g.art == "light" {
                            Section("Helligkeit") {
                                Slider(value: $hell, in: 1...100, step: 1, onEditingChanged: { e in if !e { haus.schalte(g, aktion: "helligkeit", wert: Int(hell)) } })
                                    .onAppear { hell = Double(g.helligkeit ?? 50) }
                            }
                        }
                    } else if g.gesperrt {
                        Section { Label("Gesperrt – hängt am Nova-Server und wird nie geschaltet.", systemImage: "lock.fill") }
                    }
                }
            }
            .navigationTitle(g?.name ?? "Gerät").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .presentationDetents([.medium])
    }
}
