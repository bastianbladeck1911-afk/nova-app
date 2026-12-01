// Entwurf C „Butler“: Nova spricht. Oben steht kein Dashboard, sondern ein kurzer, persönlicher Lagebericht
// in Serifenschrift – wichtige Stellen hell, der Rest leiser. Darunter ruhig und knapp das Nötige.
#if DEBUG
import SwiftUI

@available(iOS 26.0, *)
struct HeuteButler: View {
    private let sand = Color(red: 0.93, green: 0.85, blue: 0.72)

    private var bericht: AttributedString {
        var s = AttributedString("")
        func teil(_ t: String, hell: Bool) {
            var a = AttributedString(t)
            a.foregroundColor = hell ? .white : .white.opacity(0.48)
            s += a
        }
        teil("Um halb elf ", hell: true); teil("bist du beim Zahnarzt – fahr gegen zehn los. ", hell: false)
        teil("Mittags ", hell: true); teil("triffst du Lena. ", hell: false)
        teil("Der Sauerteig ", hell: true); teil("wartet seit gestern auf dich. ", hell: false)
        teil("Draußen bleibt es grau und trocken, höchstens 6°.", hell: false)
        return s
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [sand.opacity(0.16), .clear], center: .init(x: 0.15, y: 0), startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 8) {
                        Circle().fill(sand).frame(width: 7, height: 7).shadow(color: sand, radius: 5)
                        Text("Nova · Dienstag, 1. Dezember").font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.top, 12)

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Guten Morgen, Basti.")
                            .font(.system(size: 34, weight: .semibold, design: .serif))
                        Text(bericht)
                            .font(.system(size: 25, weight: .regular, design: .serif))
                            .lineSpacing(5)
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(Demo.termine.enumerated()), id: \.element.id) { i, t in
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text(t.zeit).font(.subheadline.weight(.medium)).monospacedDigit()
                                    .foregroundStyle(i == 0 ? sand : .white.opacity(0.5))
                                    .frame(width: 50, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.titel).font(.body.weight(i == 0 ? .semibold : .regular))
                                    if let o = t.ort { Text(o).font(.subheadline).foregroundStyle(.white.opacity(0.45)) }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            if i < Demo.termine.count - 1 { Divider().overlay(.white.opacity(0.08)) }
                        }
                    }

                    ScrollView(.horizontal) { HStack(spacing: 10) {
                        ForEach(Demo.erinnerungen) { e in
                            HStack(spacing: 6) {
                                Image(systemName: "circle").font(.footnote)
                                Text(e.titel).font(.footnote.weight(.medium)).lineLimit(1)
                            }
                            .foregroundStyle(e.ueberfaellig ? sand : .white.opacity(0.7))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .glassEffect(.regular.tint(e.ueberfaellig ? sand.opacity(0.25) : .clear), in: .capsule)
                        }
                    } }
                    .scrollIndicators(.hidden)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
    }
}
#endif
