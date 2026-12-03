import SwiftUI

// Relief auf der Uhr. Etappe 0: die Wand mit der Sprechtaste, noch ohne Funktion.
// Etappe 2 macht daraus „drauflosreden“: Action-Taste, Komplikation, Kurzbestätigung.

@main
struct ReliefUhrApp: App {
    var body: some Scene {
        WindowGroup {
            UhrAnsicht()
        }
    }
}

struct UhrAnsicht: View {
    @State private var gedrueckt = false
    private let wand = Color(red: 27 / 255, green: 26 / 255, blue: 25 / 255)
    private let ruf = Color(red: 1, green: 122 / 255, blue: 77 / 255)

    var body: some View {
        ZStack {
            // Putz im Streiflicht von oben links
            wand.ignoresSafeArea()
            RadialGradient(colors: [.white.opacity(0.10), .clear], center: .topLeading, startRadius: 0, endRadius: 220).ignoresSafeArea()

            VStack(spacing: 10) {
                // ERHABEN: nur zum Lesen
                Text("NOVA")
                    .font(.system(size: 34, weight: .heavy))
                    .kerning(1)
                    .foregroundStyle(Color(red: 0.47, green: 0.44, blue: 0.42))
                    .shadow(color: .white.opacity(0.2), radius: 0, x: -1, y: -1)
                    .shadow(color: .black.opacity(0.7), radius: 1, x: 1, y: 2)
                    .shadow(color: .black.opacity(0.5), radius: 7, x: 5, y: 8)
                    .accessibilityAddTraits(.isHeader)

                // NISCHE mit orangem Licht: Nova hört zu
                Button {
                    gedrueckt.toggle()
                } label: {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.45))
                        Circle().fill(ruf.opacity(gedrueckt ? 1 : 0.88)).padding(3)
                            .shadow(color: ruf.opacity(0.55), radius: gedrueckt ? 16 : 9)
                        Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
                        Image(systemName: gedrueckt ? "stop.fill" : "mic")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 78, height: 78)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sprechen")

                Text(gedrueckt ? "Zuhören folgt in Etappe 2" : "Tippen und sprechen")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(red: 241 / 255, green: 236 / 255, blue: 228 / 255).opacity(0.68))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 6)
        }
    }
}
