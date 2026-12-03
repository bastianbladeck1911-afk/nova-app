import AVFoundation
import Speech
import SwiftUI

/// Zuhören: Sprache wird auf dem Gerät zu Text – kostenlos und ohne Wartezeit aufs Netz.
/// Wer gesprochen hat und dann kurz still ist, wird von selbst gesendet.
@MainActor
@Observable
final class Zuhoerer {
    var hoert = false
    var text = ""
    var pegel: Float = 0
    var hinweis: String? = nil

    @ObservationIgnored private let motor = AVAudioEngine()
    @ObservationIgnored private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var aufgabe: SFSpeechRecognitionTask?
    @ObservationIgnored private var takt: Timer?
    @ObservationIgnored private var letzteAenderung = Date()
    @ObservationIgnored private var beginn = Date()
    @ObservationIgnored private var fertig: ((String?) -> Void)?
    @ObservationIgnored private var rohPegel: Float = 0

    /// Beginnt zuzuhören. `fertig` bekommt den Text – oder nil, wenn nichts verstanden oder abgebrochen wurde.
    func starte(fertig: @escaping (String?) -> Void) {
        guard !hoert else { return }
        self.fertig = fertig
        text = ""
        hinweis = nil
        hoert = true
        Task {
            guard await erlaubt() else {
                hinweis = "Bitte Mikrofon und Spracherkennung erlauben"
                try? await Task.sleep(for: .seconds(2.5))
                beende(senden: false)
                return
            }
            do { try beginne() } catch {
                hinweis = "Das Mikrofon ließ sich nicht starten"
                try? await Task.sleep(for: .seconds(2))
                beende(senden: false)
            }
        }
    }

    private func erlaubt() async -> Bool {
        let sprache = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard sprache else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func beginne() throws {
        guard let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), erkenner.isAvailable else {
            throw NSError(domain: "Nova", code: 1)
        }
        let sitzung = AVAudioSession.sharedInstance()
        try sitzung.setCategory(.record, mode: .measurement, options: .duckOthers)
        try sitzung.setActive(true, options: .notifyOthersOnDeactivation)
        let a = SFSpeechAudioBufferRecognitionRequest()
        a.shouldReportPartialResults = true
        if erkenner.supportsOnDeviceRecognition { a.requiresOnDeviceRecognition = true }
        anfrage = a
        let eingang = motor.inputNode
        let format = eingang.outputFormat(forBus: 0)
        eingang.removeTap(onBus: 0)
        Zuhoerer.zapfe(eingang, format, a) { [weak self] laut in
            Task { @MainActor in self?.rohPegel = laut }
        }
        motor.prepare()
        try motor.start()
        beginn = Date()
        letzteAenderung = Date()
        aufgabe = Zuhoerer.erkenne(erkenner, a) { [weak self] neu, ende in
            Task { @MainActor in
                guard let self, self.hoert else { return }
                if let neu, neu != self.text { self.text = neu; self.letzteAenderung = Date() }
                if ende { self.beende(senden: true) }
            }
        }
        takt = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hoert else { return }
                self.pegel += (self.rohPegel - self.pegel) * 0.5
                let still = Date().timeIntervalSince(self.letzteAenderung)
                if !self.text.isEmpty, still > 1.6 { self.beende(senden: true) }              // fertig gesprochen
                else if self.text.isEmpty, Date().timeIntervalSince(self.beginn) > 8 { self.beende(senden: false) }   // nichts gesagt
            }
        }
    }

    // Diese beiden Rückrufe kommen nicht vom Hauptfaden; deshalb stehen sie außerhalb der Hauptfaden-Bindung.
    nonisolated private static func zapfe(_ eingang: AVAudioInputNode, _ format: AVAudioFormat, _ a: SFSpeechAudioBufferRecognitionRequest,
                                          pegel: @escaping @Sendable (Float) -> Void) {
        eingang.installTap(onBus: 0, bufferSize: 1024, format: format) { puffer, _ in
            a.append(puffer)
            guard let kanal = puffer.floatChannelData?[0] else { return }
            var summe: Float = 0
            let n = Int(puffer.frameLength)
            for i in 0..<n { summe += kanal[i] * kanal[i] }
            let mittel = (summe / Float(max(n, 1))).squareRoot()
            pegel(min(1, max(0, (20 * log10(max(0.000_01, mittel)) + 50) / 40)))
        }
    }

    nonisolated private static func erkenne(_ erkenner: SFSpeechRecognizer, _ a: SFSpeechAudioBufferRecognitionRequest,
                                            melde: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        erkenner.recognitionTask(with: a) { ergebnis, fehler in
            melde(ergebnis?.bestTranscription.formattedString, ergebnis?.isFinal == true || fehler != nil)
        }
    }

    /// Taste noch einmal gedrückt (senden) oder „Abbrechen“.
    func beende(senden: Bool) {
        guard hoert else { return }
        hoert = false
        takt?.invalidate()
        takt = nil
        if motor.isRunning { motor.stop() }
        motor.inputNode.removeTap(onBus: 0)
        anfrage?.endAudio()
        aufgabe?.cancel()
        anfrage = nil
        aufgabe = nil
        pegel = 0
        rohPegel = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let ergebnis = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let melden = fertig
        fertig = nil
        melden?(senden && !ergebnis.isEmpty ? ergebnis : nil)
    }
}
