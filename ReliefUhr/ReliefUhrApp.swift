// Nova auf der Uhr: Taste antippen (oder die Aktionstaste drücken) und drauflosreden.
// Die Uhr nimmt auf und gibt die Aufnahme ans iPhone; dort wird daraus Text, Nova ordnet ihn ein und führt ihn aus.
// Zurück kommt die Kurzbestätigung: „Licht aus“, „Freitag 17 Uhr: Pflanzen gießen“, „läuft“.
import AppIntents
import AVFoundation
import SwiftUI
import WatchConnectivity

@main
struct ReliefUhrApp: App {
    @StateObject private var bote = Bote.shared
    var body: some Scene {
        WindowGroup { UhrAnsicht().environmentObject(bote) }
    }
}

struct UhrAnsicht: View {
    @EnvironmentObject private var bote: Bote
    private let wand = Color(red: 27 / 255, green: 26 / 255, blue: 25 / 255)
    private let ruf = Color(red: 1, green: 122 / 255, blue: 77 / 255)
    private let tinte = Color(red: 241 / 255, green: 236 / 255, blue: 228 / 255)

    var body: some View {
        ZStack {
            // Putz im Streiflicht von oben links
            wand.ignoresSafeArea()
            RadialGradient(colors: [.white.opacity(0.10), .clear], center: .topLeading, startRadius: 0, endRadius: 220).ignoresSafeArea()

            VStack(spacing: 8) {
                // NISCHE mit orangem Licht: Nova hört zu. Das Licht wird mit der Stimme heller.
                Button { bote.nimmtAuf ? bote.stopp() : bote.start() } label: {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.45))
                        Circle().fill(ruf.opacity(bote.nimmtAuf ? 1 : 0.88)).padding(3)
                            .shadow(color: ruf.opacity(0.55), radius: 9 + 14 * bote.pegel)
                        Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
                        if bote.nimmtAuf {
                            RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "mic").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 100, height: 100)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(bote.nimmtAuf ? "Fertig, senden" : "Mit Nova sprechen")
                .handGestureShortcut(.primaryAction)

                Text(bote.stand)
                    .font(.system(size: bote.wichtig ? 16 : 13, weight: bote.wichtig ? .bold : .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(bote.fehler ? ruf : tinte.opacity(bote.wichtig ? 1 : 0.68))
                    .animation(.easeInOut, value: bote.stand)
            }
            .padding(.horizontal, 6)
        }
        .sensoryFeedback(.start, trigger: bote.nimmtAuf)
        .sensoryFeedback(.success, trigger: bote.bestaetigt)
    }
}

final class Bote: NSObject, ObservableObject, WCSessionDelegate, AVAudioRecorderDelegate {
    static let shared = Bote()
    @Published var stand = "Tippen und sprechen"
    @Published var fehler = false
    @Published var wichtig = false            // Kurzbestätigung von Nova: groß zeigen
    @Published var bestaetigt = 0
    @Published var nimmtAuf = false
    @Published var pegel: CGFloat = 0
    private var rekorder: AVAudioRecorder?
    private var takt: Timer?
    // Freihändig: wer gesprochen hat und dann 1,5 s still ist, wird automatisch gesendet; ganz ohne Sprechen wird nach 8 s verworfen.
    private var gesprochen = false
    private var stilleSeit: Date?
    private var beginnZeit = Date()
    private var verwerfen = false

    override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }

    func start() {
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async { ok ? self.beginne() : self.setze("Bitte das Mikrofon für Nova erlauben.", fehler: true) }
        }
    }

    private func beginne() {
        let ziel = FileManager.default.temporaryDirectory.appendingPathComponent("nova-\(Int(Date().timeIntervalSince1970)).m4a")
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.record, mode: .default)
            try s.setActive(true)
            let r = try AVAudioRecorder(url: ziel, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000,
                                                               AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue])
            r.isMeteringEnabled = true
            r.delegate = self
            guard r.record(forDuration: 90) else { throw NSError(domain: "Nova", code: 1) }
            rekorder = r
            nimmtAuf = true
            gesprochen = false; stilleSeit = nil; verwerfen = false; beginnZeit = Date()
            setze("Ich höre", fehler: false)
            takt = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let r = self.rekorder else { return }
                r.updateMeters()
                let db = r.averagePower(forChannel: 0)
                self.pegel = CGFloat(max(0, min(1, (db + 50) / 50)))
                if db > -32 { self.gesprochen = true; self.stilleSeit = nil }
                else if self.gesprochen {
                    if self.stilleSeit == nil { self.stilleSeit = Date() }
                    if Date().timeIntervalSince(self.stilleSeit!) > 1.5 { self.stopp() }       // fertig gesprochen: senden
                } else if Date().timeIntervalSince(self.beginnZeit) > 8 {
                    self.verwerfen = true; self.stopp()                                         // nichts gesagt: nicht senden
                }
            }
        } catch {
            setze("Das Mikrofon ließ sich nicht starten.", fehler: true)
        }
    }

    func stopp() { rekorder?.stop() }        // der Rest passiert in audioRecorderDidFinishRecording

    func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully ok: Bool) {
        takt?.invalidate(); takt = nil
        rekorder = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        DispatchQueue.main.async { self.nimmtAuf = false; self.pegel = 0 }
        if verwerfen { try? FileManager.default.removeItem(at: r.url); setze("Nichts gehört – nicht gesendet.", fehler: false); return }
        guard ok else { setze("Aufnahme fehlgeschlagen.", fehler: true); return }
        let s = WCSession.default
        guard s.activationState == .activated else { setze("Keine Verbindung zum iPhone.", fehler: true); return }
        s.transferFile(r.url, metadata: ["art": "sprache", "zeit": Date().timeIntervalSince1970])
        // Eine Datei allein weckt die iPhone-App nicht – eine kurze Nachricht schon. Dann holt sie die Aufnahme ab.
        if s.isReachable {
            s.sendMessage(["art": "wecken"], replyHandler: { _ in }, errorHandler: { _ in })
            setze("Wird übergeben …", fehler: false)
        } else {
            setze("Geht los, sobald dein iPhone erreichbar ist.", fehler: false)
        }
    }

    // Das iPhone meldet zurück: erst „Verstehe …“, dann Novas Kurzbestätigung
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let t = message["stand"] as? String else { return }
        let istFehler = message["fehler"] as? Bool ?? false
        setze(t, fehler: istFehler, wichtig: !istFehler && t != "Verstehe …")
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        if error != nil { setze("Übergabe ans iPhone fehlgeschlagen.", fehler: true) }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    private func setze(_ t: String, fehler f: Bool, wichtig w: Bool = false) {
        DispatchQueue.main.async {
            self.stand = t; self.fehler = f; self.wichtig = w
            if w { self.bestaetigt += 1 }
        }
    }
}

// MARK: Aktionstaste und Kurzbefehle: „Mit Nova sprechen“ öffnet Nova und nimmt sofort auf.

struct MitNovaSprechen: AppIntent {
    static let title: LocalizedStringResource = "Mit Nova sprechen"
    static let description = IntentDescription("Öffnet Nova auf der Uhr und startet sofort die Aufnahme.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if Bote.shared.nimmtAuf { Bote.shared.stopp() } else { Bote.shared.start() }   // nochmal drücken = sofort senden
        return .result()
    }
}

struct NovaUhrKurzbefehle: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MitNovaSprechen(), phrases: ["Mit \(.applicationName) sprechen", "\(.applicationName) zuhören"],
                    shortTitle: "Mit Nova sprechen", systemImageName: "mic.fill")
    }
}
