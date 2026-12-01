// Nova auf der Apple Watch: ein großer Mikrofon-Knopf. Was du sagst, geht übers iPhone an Nova;
// Nova ordnet es dem passenden Projekt zu und arbeitet im Hintergrund. Das Ergebnis steht danach im Chat des Projekts.
import SwiftUI
import WatchConnectivity

@main
struct NovaUhrApp: App {
    @StateObject private var bote = Bote.shared
    var body: some Scene {
        WindowGroup { UhrAnsicht().environmentObject(bote) }
    }
}

struct UhrAnsicht: View {
    @EnvironmentObject private var bote: Bote

    var body: some View {
        VStack(spacing: 10) {
            TextFieldLink(prompt: Text("Was soll Nova tun?")) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 104, height: 104)
                    .background(Circle().fill(Color.blue.gradient))
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            } onSubmit: { text in
                bote.schicke(text)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mit Nova sprechen")

            Text(bote.stand)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(bote.fehler ? Color.orange : .secondary)
                .animation(.easeInOut, value: bote.stand)
        }
        .padding(.horizontal, 6)
    }
}

/// Bringt die Nachricht zum iPhone (WatchConnectivity). Ist das iPhone gerade nicht erreichbar,
/// stellt iOS sie zu, sobald es wieder da ist.
final class Bote: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = Bote()
    @Published var stand = "Tippen und sprechen"
    @Published var fehler = false

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func schicke(_ roh: String) {
        let text = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let d: [String: Any] = ["art": "eingang", "text": text, "zeit": Date().timeIntervalSince1970]
        let s = WCSession.default
        setze("Wird übergeben …", fehler: false)
        guard s.activationState == .activated, s.isReachable else {
            s.transferUserInfo(d)
            setze("Geht los, sobald dein iPhone erreichbar ist.", fehler: false)
            return
        }
        s.sendMessage(d, replyHandler: { r in
            if r["ok"] as? Bool == true { self.setze("Nova kümmert sich darum. Das Ergebnis steht danach im passenden Projekt.", fehler: false) }
            else { self.setze((r["fehler"] as? String) ?? "Nova hat es nicht angenommen.", fehler: true) }
        }, errorHandler: { _ in
            s.transferUserInfo(d)
            self.setze("Geht los, sobald dein iPhone erreichbar ist.", fehler: false)
        })
    }

    private func setze(_ t: String, fehler f: Bool) {
        DispatchQueue.main.async { self.stand = t; self.fehler = f }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
}
