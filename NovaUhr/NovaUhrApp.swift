// Nova auf der Apple Watch: Knopf antippen und sofort sprechen, nochmal antippen zum Senden.
// Die Uhr nimmt auf und schickt die Aufnahme ans iPhone; das iPhone macht daraus Text und gibt ihn an Nova.
// Nova ordnet ihn dem passenden Projekt zu und antwortet dort – nachzulesen im Chat auf iPhone, iPad oder PC.
import SwiftUI
import AVFoundation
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
            Button { bote.nimmtAuf ? bote.stopp() : bote.start() } label: {
                ZStack {
                    Circle().fill((bote.nimmtAuf ? Color.red : Color.blue).gradient)
                    Circle().stroke(.white.opacity(0.25), lineWidth: 1)
                    if bote.nimmtAuf {
                        Circle().stroke(.white.opacity(0.5), lineWidth: 3).scaleEffect(1 + bote.pegel * 0.25)
                    }
                    Image(systemName: bote.nimmtAuf ? "stop.fill" : "mic.fill")
                        .font(.system(size: 40, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 104, height: 104)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(bote.nimmtAuf ? "Aufnahme beenden und senden" : "Mit Nova sprechen")
            .handGestureShortcut(.primaryAction)

            Text(bote.stand)
                .font(.footnote).multilineTextAlignment(.center)
                .foregroundStyle(bote.fehler ? Color.orange : .secondary)
                .animation(.easeInOut, value: bote.stand)
        }
        .padding(.horizontal, 6)
        .sensoryFeedback(.start, trigger: bote.nimmtAuf)
    }
}

final class Bote: NSObject, ObservableObject, WCSessionDelegate, AVAudioRecorderDelegate {
    static let shared = Bote()
    @Published var stand = "Tippen und sprechen"
    @Published var fehler = false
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
            setze("Ich höre zu … sendet von selbst, wenn du fertig bist", fehler: false)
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

    // Das iPhone meldet zurück, was angekommen ist
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let t = message["stand"] as? String { setze(t, fehler: message["fehler"] as? Bool ?? false) }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        if error != nil { setze("Übergabe ans iPhone fehlgeschlagen.", fehler: true) }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    private func setze(_ t: String, fehler f: Bool) {
        DispatchQueue.main.async { self.stand = t; self.fehler = f }
    }
}

// MARK: Aktionstaste (Apple Watch Ultra) und Kurzbefehle: „Mit Nova sprechen“ öffnet Nova und nimmt sofort auf.
import AppIntents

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
