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

    @ObservationIgnored private var sitzung = 0                 // jede Aufnahme hat eine Nummer; Altes darf Neues nie starten
    @ObservationIgnored private var startAufgabe: Task<Void, Never>?

    /// Beginnt zuzuhören. `fertig` bekommt den Text – oder nil, wenn nichts verstanden oder abgebrochen wurde.
    func starte(fertig: @escaping (String?) -> Void) {
        guard !hoert else { return }
        sitzung += 1
        let meine = sitzung
        self.fertig = fertig
        text = ""
        hinweis = nil
        hoert = true
        startAufgabe?.cancel()
        startAufgabe = Task {
            let ok = await erlaubt()
            // Während der Frage nach der Erlaubnis kann abgebrochen worden sein: dann nie das Mikrofon öffnen
            guard gilt(meine) else { return }
            guard ok else {
                hinweis = "Bitte Mikrofon und Spracherkennung erlauben"
                try? await Task.sleep(for: .seconds(2.5))
                if gilt(meine) { beende(senden: false) }
                return
            }
            do { try beginne(meine) } catch {
                raeumeAudioAuf()
                guard gilt(meine) else { return }
                hinweis = "Das Mikrofon ließ sich nicht starten"
                try? await Task.sleep(for: .seconds(2))
                if gilt(meine) { beende(senden: false) }
            }
        }
    }

    /// Gehört diese Nummer noch zur laufenden Aufnahme?
    func gilt(_ nummer: Int) -> Bool { hoert && nummer == sitzung && !Task.isCancelled }

    private func erlaubt() async -> Bool {
        let sprache = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard sprache else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func beginne(_ meine: Int) throws {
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
                guard let self, self.hoert, self.sitzung == meine else { return }
                if let neu, neu != self.text { self.text = neu; self.letzteAenderung = Date() }
                if ende { self.beende(senden: true) }
            }
        }
        takt = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hoert, self.sitzung == meine else { return }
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

    /// Taste noch einmal gedrückt (senden) oder „Abbrechen“. Räumt das Mikrofon in jedem Fall auf.
    func beende(senden: Bool) {
        let lief = hoert
        hoert = false
        sitzung += 1                                            // alles, was noch unterwegs ist, gehört ab jetzt zu einer alten Aufnahme
        startAufgabe?.cancel()
        startAufgabe = nil
        raeumeAudioAuf()
        let ergebnis = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let melden = fertig
        fertig = nil
        if lief { melden?(senden && !ergebnis.isEmpty ? ergebnis : nil) }
    }

    /// Mikrofon und Erkennung schließen – darf beliebig oft laufen.
    private func raeumeAudioAuf() {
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
    }
}
