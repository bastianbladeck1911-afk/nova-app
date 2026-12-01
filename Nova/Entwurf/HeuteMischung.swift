// Entwurf A/B: Apples Aufbau (großer Titel, Abschnitte, Symbol-Kacheln, Zeilen) auf dem lebendigen Himmel aus B, alles in Glas.
#if DEBUG
import SwiftUI

@available(iOS 26.0, *)
struct HeuteMischung: View {
    var unten = ProcessInfo.processInfo.arguments.contains("-Unten")

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    wetter.padding(.bottom, 14)

                    Kopf("Gerade wichtig")
                    GlasGruppe {
                        ForEach(Array(Demo.meldungen.enumerated()), id: \.element.id) { i, m in
                            Zeile(trenner: i > 0) {
                                Kachel(symbol: m.symbol, farbe: m.farbe)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.titel).font(.body.weight(.semibold))
                                    Text(m.text).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.4))
                            }
                        }
                    }

                    Kopf("Dein Tag").padding(.top, 14)
                    GlasGruppe {
                        Zeitleiste().padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
                        ForEach(Demo.termine) { t in
                            Zeile(trenner: true) {
                                Capsule().fill(t.farbe).frame(width: 4, height: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.titel)
                                    if let o = t.ort { Text(o).font(.subheadline).foregroundStyle(.white.opacity(0.6)) }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(t.zeit).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    Text(t.ende).font(.footnote).foregroundStyle(.white.opacity(0.55)).monospacedDigit()
                                }
                            }
                        }
                    }

                    Kopf("Erinnerungen").padding(.top, 14)
                    GlasGruppe {
                        ForEach(Array(Demo.erinnerungen.enumerated()), id: \.element.id) { i, e in
                            Zeile(trenner: i > 0) {
                                Image(systemName: "circle").font(.title2)
                                    .foregroundStyle(e.ueberfaellig ? Color.orange : .white.opacity(0.55))
                                Text(e.titel)
                                Spacer()
                                Text(e.wann).font(.subheadline)
                                    .foregroundStyle(e.ueberfaellig ? Color.orange : .white.opacity(0.55))
                            }
                        }
                        Zeile(trenner: true) {
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.white.opacity(0.85))
                            Text("Neue Erinnerung").foregroundStyle(.white.opacity(0.6))
                            Spacer()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .defaultScrollAnchor(unten ? .bottom : .top)
            .scrollIndicators(.hidden)
            .background { Himmel().ignoresSafeArea() }
            .navigationTitle("Guten Morgen")
            .navigationSubtitle("Dienstag, 1. Dezember")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { Image(systemName: "gearshape") }
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var wetter: some View {
        HStack(alignment: .center, spacing: 14) {
            Text("4°").font(.system(size: 64, weight: .thin, design: .rounded))
            VStack(alignment: .leading, spacing: 3) {
                Label("Bedeckt", systemImage: "cloud.fill").font(.headline)
                Text("1° bis 6° · bleibt trocken").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Label("Heubach", systemImage: "location.fill").font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 4)
    }
}

@available(iOS 26.0, *)
private struct Kopf: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title3.weight(.semibold)).padding(.horizontal, 4).padding(.bottom, 2)
    }
}

@available(iOS 26.0, *)
private struct GlasGruppe<Inhalt: View>: View {
    @ViewBuilder let inhalt: Inhalt
    var body: some View {
        VStack(spacing: 0) { inhalt }
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}

@available(iOS 26.0, *)
private struct Zeile<Inhalt: View>: View {
    var trenner: Bool
    @ViewBuilder let inhalt: Inhalt
    var body: some View {
        VStack(spacing: 0) {
            if trenner { Divider().overlay(.white.opacity(0.12)).padding(.leading, 62) }
            HStack(spacing: 14) { inhalt }
                .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}

@available(iOS 26.0, *)
private struct Kachel: View {
    let symbol: String, farbe: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(farbe.gradient, in: .rect(cornerRadius: 8))
    }
}
#endif
