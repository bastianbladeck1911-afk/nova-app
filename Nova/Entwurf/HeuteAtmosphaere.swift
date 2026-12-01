// Entwurf B „Atmosphäre“: ein lebendiger Himmel, der sich nach Tageszeit und Wetter färbt und langsam atmet.
// Darüber Glas: die Lage, dein Tag als Zeitleiste (wie die Stundenleiste der Wetter-App), Erinnerungen.
#if DEBUG
import SwiftUI

@available(iOS 26.0, *)
struct HeuteAtmosphaere: View {
    var body: some View {
        ZStack {
            Himmel().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dienstag, 1. Dezember")
                            .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.7))
                        Text("Guten Morgen, Basti")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                    }
                    .padding(.top, 8)

                    HStack(alignment: .center, spacing: 14) {
                        Text("4°").font(.system(size: 76, weight: .thin, design: .rounded))
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Bedeckt in Heubach", systemImage: "cloud.fill").font(.headline)
                            Text("1° bis 6° · bleibt trocken").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        }
                    }

                    VStack(spacing: 10) {
                        ForEach(Demo.meldungen) { m in
                            HStack(spacing: 14) {
                                Image(systemName: m.symbol)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(m.farbe)
                                    .frame(width: 38, height: 38)
                                    .background(m.farbe.opacity(0.18), in: .circle)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.titel).font(.headline)
                                    Text(m.text).font(.subheadline).foregroundStyle(.white.opacity(0.75))
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(14)
                            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Dein Tag", systemImage: "calendar").font(.footnote.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Zeitleiste()
                    }
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Erinnerungen", systemImage: "checklist").font(.footnote.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        ForEach(Demo.erinnerungen) { e in
                            HStack(spacing: 12) {
                                Image(systemName: "circle").font(.title3)
                                    .foregroundStyle(e.ueberfaellig ? Color.orange : .white.opacity(0.6))
                                Text(e.titel)
                                Spacer()
                                Text(e.wann).font(.subheadline)
                                    .foregroundStyle(e.ueberfaellig ? Color.orange : .white.opacity(0.6))
                            }
                        }
                    }
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
    }
}

/// Grauer Wintermorgen mit warmem Licht am Horizont; die Punkte wandern langsam, der Himmel „atmet“.
@available(iOS 26.0, *)
struct Himmel: View {
    var body: some View {
        TimelineView(.animation) { zeit in
            let t = zeit.date.timeIntervalSinceReferenceDate
            let a = Float(sin(t / 7) * 0.08), b = Float(cos(t / 9) * 0.07)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45 + b], [0.5 + a, 0.5 - b], [1, 0.4 - a],
                [0, 1], [0.5 - a, 1], [1, 1],
            ], colors: [
                Color(red: 0.10, green: 0.12, blue: 0.22), Color(red: 0.16, green: 0.19, blue: 0.32), Color(red: 0.12, green: 0.14, blue: 0.25),
                Color(red: 0.30, green: 0.33, blue: 0.45), Color(red: 0.42, green: 0.42, blue: 0.52), Color(red: 0.33, green: 0.34, blue: 0.47),
                Color(red: 0.62, green: 0.47, blue: 0.40), Color(red: 0.78, green: 0.58, blue: 0.44), Color(red: 0.55, green: 0.42, blue: 0.42),
            ])
        }
    }
}

/// Der Tag von jetzt bis zum Abend: Termine als Glas-Blöcke auf einer Stundenleiste, „Jetzt“ als leuchtender Strich.
@available(iOS 26.0, *)
struct Zeitleiste: View {
    private let von = 9.0, bis = 22.0, breite: CGFloat = 64

    var body: some View {
        ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Int(von)..<Int(bis), id: \.self) { h in
                        VStack(alignment: .leading) {
                            Text("\(h)").font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.55))
                            Spacer()
                        }
                        .frame(width: breite, height: 92, alignment: .leading)
                        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.top, 16) }
                    }
                }
                ForEach(Demo.termine) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.zeit).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(t.farbe)
                        Text(t.titel).font(.caption.weight(.semibold)).lineLimit(2)
                    }
                    .padding(8)
                    .frame(width: max(CGFloat(t.dauer) * breite - 4, 96), height: 60, alignment: .topLeading)
                    .background(t.farbe.opacity(0.22), in: .rect(cornerRadius: 12))
                    .overlay(alignment: .leading) { Capsule().fill(t.farbe).frame(width: 3).padding(.vertical, 8) }
                    .offset(x: CGFloat(t.beginn - von) * breite, y: 24)
                }
                Capsule().fill(.white).frame(width: 2, height: 76)
                    .shadow(color: .white.opacity(0.8), radius: 6)
                    .offset(x: CGFloat(Demo.jetzt - von) * breite, y: 16)
            }
            .frame(width: CGFloat(bis - von) * breite, height: 92, alignment: .topLeading)
        }
        .scrollIndicators(.hidden)
    }
}
#endif
