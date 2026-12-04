import SwiftUI

// MARK: Was die Ansichten zeigen

struct Termin: Identifiable {
    let id = UUID()
    var von: Int        // Minuten seit Mitternacht
    var bis: Int
    var titel: String
    var ort: String
}

struct Erinnerung: Identifiable {
    var id: String
    var titel: String
    var bis: String = ""
    var erledigt = false
}

struct Lampe: Identifiable, Equatable {
    let id: String
    var kurz: String
    var an: Bool
    var hell: Int                       // Prozent
    var rgb: SIMD3<Float>               // Lichtfarbe
    var tv = false
    var dimmbar = true
    var farbig = false
    var erreichbar = true
}

struct Raum: Identifiable {
    var id: String { name }
    var name: String
    var info: String = ""
    var meldet = false                  // oranger Punkt vor der Info (z. B. Bewegung)
    var lampen: [Lampe]
}

struct Szene: Identifiable {
    var id: String
    var name: String
    var gilt = false
    var raum = ""                       // leer = gilt für mehrere Räume
    var hell: [String: Int] = [:]       // nur Beispieldaten: Lampe → Helligkeit
}

struct Rueckfrage: Equatable {
    /// Kennung genau dieser Frage; eine Antwort gilt nur für sie
    var id: String
    var text: String
    var optionen: [String]
}

struct Auftrag: Identifiable, Equatable {
    enum Zustand { case laeuft, frage, fertig, fehler }
    let id: String
    var pid: String
    var titel: String
    var anteil: Double
    var zustand: Zustand
    var stand: String = ""
    var ergebnis: String = ""
    var frage: Rueckfrage? = nil
    var restSekunden: Int? = nil

    var rest: String {
        guard zustand == .laeuft, let s = restSekunden else { return "" }
        return s < 90 ? "noch etwa 1 Min" : "noch etwa \(Int((Double(s) / 60).rounded())) Min"
    }
}

struct Wortwechsel: Identifiable, Equatable {
    let id = UUID()
    var vonNova: Bool
    var text: String
    var wartet = false
}

enum Lampenfarben {
    static let alle: [(name: String, rgb: SIMD3<Float>, hs: (Double, Double))] = [
        ("Warm", [1, 0.70, 0.40], (30, 60)), ("Weich", [1, 0.82, 0.62], (32, 38)), ("Tag", [0.92, 0.95, 1], (218, 8)),
        ("Glut", [1, 0.42, 0.22], (15, 78)), ("Rosa", [1, 0.45, 0.62], (341, 55)), ("Blau", [0.36, 0.58, 1], (219, 64)),
        ("Grün", [0.42, 0.95, 0.62], (143, 56)),
    ]

    /// Lichtfarbe aus dem, was Home Assistant meldet: Farbton und Sättigung oder Farbtemperatur.
    static func rgb(_ licht: KernLicht?) -> SIMD3<Float> {
        if let hs = licht?.hs, hs.count == 2, hs[1] > 3 {
            let h = Float(hs[0]).truncatingRemainder(dividingBy: 360) / 60, s = Float(hs[1]) / 100
            let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
            let c: SIMD3<Float>
            switch Int(h) {
            case 0: c = [1, x, 0]
            case 1: c = [x, 1, 0]
            case 2: c = [0, 1, x]
            case 3: c = [0, x, 1]
            case 4: c = [x, 0, 1]
            default: c = [1, 0, x]
            }
            return SIMD3<Float>(repeating: 1 - s) + c * s
        }
        if let k = licht?.kelvin, k > 0 {
            let t = max(0, min(1, (Float(k) - 2200) / 4300))
            return SIMD3<Float>(1, 0.70, 0.40) * (1 - t) + SIMD3<Float>(0.92, 0.95, 1) * t
        }
        return [1, 0.82, 0.62]
    }
}

func uhrzeit(_ minuten: Int) -> String {
    String(format: "%02d:%02d", minuten / 60, minuten % 60)
}

func prozent(_ anteil: Double) -> String {
    "\(Int((anteil * 100).rounded())) %"
}

// MARK: Die Welt, wie Nova sie kennt

/// Ein Stand für alle Ansichten. Zeigt sofort den letzten bekannten Stand und frischt im Hintergrund auf.
/// Ohne Serveradresse (Bildprobe im Simulator) stehen hier die Beispieldaten des Entwurfs.
@MainActor
@Observable
final class Welt {
    var termine: [Termin] = []
    var erinnerungen: [Erinnerung] = []
    var raeume: [Raum] = []
    var szenen: [Szene] = []
    var auftraege: [Auftrag] = []
    var gespraech: [Wortwechsel] = []
    /// Aufträge, die im Chat noch „läuft“ stehen haben: Eintrag, Wortlaut und was es vor dem Absenden schon gab
    @ObservationIgnored private var imChat: [(eintrag: UUID, text: String, bekannt: Set<String>, seit: Date, auftrag: String?)] = []
    @ObservationIgnored private var vergeben: Set<String> = []      // jeder Auftrag gehört zu höchstens einem Chat-Eintrag
    var verbunden = false
    var hausHinweis: String? = nil
    var wetter = ""
    /// Auftrag, zu dem eine Meldung geführt hat: die Aufträge-Ansicht zeigt ihn zuerst.
    var gewaehlterAuftrag: String? = nil
    /// „Öffne meine Projekte“: jede Erhöhung wechselt zum Reiter; `labOffen` zeigt gleich das Trading Lab
    var projektRuf = 0
    var labOffen = false
    let beispiel: Bool

    @ObservationIgnored private var marke = ""
    @ObservationIgnored private var schleife: Task<Void, Never>?
    @ObservationIgnored private var eben: [String: Date] = [:]      // eben selbst geschaltet: Serverstand kurz nicht übernehmen

    init() {
        beispiel = !Verbindung.eingerichtet || UserDefaults.standard.bool(forKey: "beispiel")
        if beispiel { fuelleBeispiel() }
    }

    // ------------------------------------------------------------------ Zuhause

    var lampen: [Lampe] { raeume.flatMap { $0.lampen }.filter { !$0.tv } }
    var lichterAn: Int { lampen.filter { $0.an }.count }
    var hausStand: String {
        if let hausHinweis { return hausHinweis }
        return lichterAn == 0 ? "alle Lichter aus" : (lichterAn == 1 ? "1 Licht an" : "\(lichterAn) Lichter an")
    }
    var hausStandMitOrt: String {
        guard lichterAn > 0, hausHinweis == nil else { return hausStand }
        var orte: [String] = []
        for r in raeume where r.lampen.contains(where: { $0.an && !$0.tv }) && !orte.contains(r.name) { orte.append(r.name) }
        return hausStand + " · " + orte.prefix(2).joined(separator: ", ") + (orte.count > 2 ? " …" : "")
    }

    func lampe(_ id: String) -> Lampe? {
        raeume.flatMap { $0.lampen }.first { $0.id == id }
    }

    private func aendere(_ id: String, _ f: (inout Lampe) -> Void) {
        for r in raeume.indices {
            for l in raeume[r].lampen.indices where raeume[r].lampen[l].id == id { f(&raeume[r].lampen[l]) }
        }
        eben[id] = Date()
    }

    /// Die Kachel reagiert sofort; der Kern bestätigt. Schlägt es fehl, geht sie sichtbar zurück.
    func schalte(_ id: String) {
        guard let vorher = lampe(id) else { return }
        aendere(id) { $0.an.toggle() }
        sende(id, aktion: vorher.an ? "aus" : "an", wert: nil, zurueck: vorher)
    }

    func dimme(_ id: String, auf hell: Int, fertig: Bool) {
        guard let vorher = lampe(id) else { return }
        let h = max(1, min(100, hell))
        aendere(id) { $0.an = true; $0.hell = h }
        if fertig { sende(id, aktion: "helligkeit", wert: h, zurueck: vorher) }
    }

    func faerbe(_ id: String, _ nr: Int) {
        guard let vorher = lampe(id), Lampenfarben.alle.indices.contains(nr) else { return }
        aendere(id) { $0.an = true; $0.rgb = Lampenfarben.alle[nr].rgb }
        sende(id, aktion: "farbe", wert: [Lampenfarben.alle[nr].hs.0, Lampenfarben.alle[nr].hs.1], zurueck: vorher)
    }

    func stelle(_ szene: Szene) {
        if beispiel {
            for r in raeume.indices {
                for l in raeume[r].lampen.indices {
                    let id = raeume[r].lampen[l].id
                    if raeume[r].lampen[l].tv { if szene.hell.isEmpty { raeume[r].lampen[l].an = false }; continue }
                    raeume[r].lampen[l].an = szene.hell[id] != nil
                    if let h = szene.hell[id] { raeume[r].lampen[l].hell = h }
                }
            }
            for i in szenen.indices { szenen[i].gilt = !szene.hell.isEmpty && szenen[i].id == szene.id }
            return
        }
        for i in szenen.indices { szenen[i].gilt = szenen[i].id == szene.id }
        Task {
            _ = try? await Verbindung.schicke("schalten", ["id": szene.id, "aktion": "an"], als: KernOk.self)
            await frische()
        }
    }

    private func sende(_ id: String, aktion: String, wert: Any?, zurueck: Lampe) {
        guard !beispiel else { return }
        Task {
            do {
                var daten: [String: Any] = ["id": id, "aktion": aktion]
                if let wert { daten["wert"] = wert }
                _ = try await Verbindung.schicke("schalten", daten, als: KernOk.self)
            } catch {
                aendere(id) { $0 = zurueck }
                eben[id] = nil
                hausHinweis = (error as? LocalizedError)?.errorDescription ?? "Das Schalten hat nicht geklappt."
            }
        }
    }

    // ------------------------------------------------------------------ Aufträge

    var held: Auftrag? {
        if let g = gewaehlterAuftrag, let a = auftraege.first(where: { $0.id == g }) { return a }
        return auftraege.first { $0.zustand == .frage } ?? auftraege.first { $0.zustand == .laeuft }
    }
    var auftragsStand: String {
        let l = auftraege.filter { $0.zustand == .laeuft }.count, f = auftraege.filter { $0.zustand == .frage }.count
        var teile: [String] = []
        if l > 0 { teile.append(l == 1 ? "1 läuft" : "\(l) laufen") }
        if f > 0 { teile.append(f == 1 ? "1 wartet auf dich" : "\(f) warten auf dich") }
        return teile.isEmpty ? "nichts offen" : teile.joined(separator: " · ")
    }
    var wartetAufDich: Bool { auftraege.contains { $0.zustand == .frage } }

    /// Die Antwort gilt genau für diese Frage. Ist sie inzwischen nicht mehr offen, lehnt der Kern ab und die Ansicht zeigt den wahren Stand.
    func beantworte(_ auftrag: Auftrag, mit text: String) {
        guard let frage = auftrag.frage, !frage.id.isEmpty, !auftrag.pid.isEmpty else { return }
        if let i = auftraege.firstIndex(where: { $0.id == auftrag.id }) {
            auftraege[i].zustand = .laeuft
            auftraege[i].frage = nil
            auftraege[i].stand = "Macht mit deiner Antwort weiter"
        }
        guard !beispiel else { return }
        Task {
            do {
                _ = try await Verbindung.schicke("antwort", ["pid": auftrag.pid, "aid": auftrag.id, "frage_id": frage.id, "text": text, "quelle": "app"], als: KernOk.self)
                Meldungen.shared.entferne(aid: auftrag.id)
            } catch {
                hausHinweis = nil
                gespraech.append(Wortwechsel(vonNova: true, text: (error as? LocalizedError)?.errorDescription ?? "Die Antwort ist nicht angekommen."))
            }
            await frische()
        }
    }

    // ------------------------------------------------------------------ Sprechen und Tippen

    /// Eine Eingabe – gesprochen oder getippt, vom iPhone oder von der Uhr. Gibt die Kurzbestätigung zurück.
    @discardableResult
    func eingabe(_ text: String, quelle: String = "app") async -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "Ich habe nichts verstanden." }
        gespraech.append(Wortwechsel(vonNova: false, text: t))
        let klein = t.lowercased()
        if quelle != "uhr", klein.range(of: "^(nova[ ,]+)?(öffne|zeig|zeige)( mir)?( meinen| meine| mein| das| die| den)? (projekte|trading[ -]?(lab|bot|bots))[.!]*$", options: .regularExpression) != nil {
            labOffen = klein.contains("trading")
            projektRuf += 1
            gespraech.append(Wortwechsel(vonNova: true, text: labOffen ? "Ich öffne das Trading Lab." : "Ich öffne deine Projekte."))
            return labOffen ? "Trading Lab" : "Projekte"
        }
        if beispiel {
            return sage("In dieser Fassung bin ich nicht mit dem Nova-Server verbunden.")
        }
        gespraech.append(Wortwechsel(vonNova: true, text: "", wartet: true))
        if t.lowercased().hasPrefix("guten morgen") || t.lowercased().hasPrefix("moin") || t.lowercased().hasPrefix("morgenüberblick") {
            await Meldungen.shared.meldeJetzt()        // erst den frischen Kalender hinschicken, dann fragen
        }
        if !verbunden { await frische() }              // Kaltstart (etwa von der Uhr): erst wissen, was es schon gab
        let bekannt = Set(auftraege.map { $0.id })
        do {
            let a = try await Verbindung.schicke("eingabe", ["text": t, "quelle": quelle], als: KernAntwort.self, frist: 30)
            switch a.art {
            case "termin", "erinnerung":
                return sage(trageEin(a))
            case "frage":
                var antwort = ""
                for try await teil in Verbindung.frage(t) {
                    antwort += teil
                    ersetzeLetzte(antwort, wartet: true)
                }
                return sage(antwort.isEmpty ? "Dazu habe ich gerade keine Antwort." : antwort)
            default:
                let kurz = sage(a.kurz ?? "läuft")
                if kurz == "läuft", let eintrag = gespraech.last?.id {
                    imChat.append((eintrag, String(t.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160)), bekannt, Date(), nil))
                }
                await frische()
                meldeImChat()
                return kurz
            }
        } catch {
            return sage((error as? LocalizedError)?.errorDescription ?? "Ich erreiche den Nova-Server gerade nicht.")
        }
    }

    /// Sobald ein Auftrag fertig ist oder nachfragt, steht das auch im Chat an der Stelle von „läuft“.
    private func meldeImChat() {
        // Schnellbefehle legen keinen Auftrag an: was nach einer Minute keinen hat, wartet nicht weiter
        imChat.removeAll { $0.auftrag == nil && Date().timeIntervalSince($0.seit) > 60 }
        for offen in imChat {
            var kennung = offen.auftrag
            if kennung == nil {
                // Die Liste ist neueste zuerst: der älteste noch freie passende Auftrag gehört zum ältesten Eintrag
                kennung = auftraege.last(where: { a in
                    !offen.bekannt.contains(a.id) && !vergeben.contains(a.id) && !a.titel.isEmpty
                        && (a.titel == offen.text || (a.titel.count >= 60 && offen.text.hasPrefix(a.titel.trimmingCharacters(in: CharacterSet(charactersIn: "… ")))))
                })?.id
                if let k = kennung, let n = imChat.firstIndex(where: { $0.eintrag == offen.eintrag }) {
                    imChat[n].auftrag = k
                    vergeben.insert(k)
                }
            }
            guard let a = auftraege.first(where: { $0.id == kennung }), let i = gespraech.firstIndex(where: { $0.id == offen.eintrag }) else { continue }
            switch a.zustand {
            case .laeuft: continue
            case .frage:
                let frage = a.frage.map { "Rückfrage: " + $0.text } ?? "Ich habe eine Rückfrage."
                gespraech[i].text = a.ergebnis.isEmpty ? frage : a.ergebnis + "\n\n" + frage
            case .fertig, .fehler:
                gespraech[i].text = a.ergebnis.isEmpty ? (a.zustand == .fehler ? "Das hat nicht geklappt." : "Fertig.") : a.ergebnis
                imChat.removeAll { $0.eintrag == offen.eintrag }
            }
        }
    }

    private func trageEin(_ a: KernAntwort) -> String {
        let leser = ISO8601DateFormatter()
        leser.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        leser.timeZone = .current
        let wann = a.wann.flatMap { leser.date(from: $0) }
        let bis = a.bis.flatMap { leser.date(from: $0) }
        let titel = (a.titel ?? "").isEmpty ? "Ohne Titel" : a.titel!
        let ok: Bool
        if a.art == "termin", let wann {
            ok = Kalender.shared.legeTerminAn(titel: titel, von: wann, bis: bis)
        } else {
            ok = Kalender.shared.legeErinnerungAn(titel: titel, wann: wann)
        }
        Task { await ladeKalender() }
        guard ok else { return "Das konnte ich nicht eintragen. Erlaube Nova bitte den Zugriff auf Kalender und Erinnerungen." }
        let was = a.art == "termin" ? "Termin" : "Erinnerung"
        return "\(was): \(a.kurz ?? titel)" + (a.unsicher == true ? " – falls du es anders meintest, sag es mir." : "")
    }

    private func sage(_ text: String) -> String {
        ersetzeLetzte(text, wartet: false)
        return text
    }

    private func ersetzeLetzte(_ text: String, wartet: Bool) {
        if let i = gespraech.indices.last, gespraech[i].vonNova, gespraech[i].wartet {
            gespraech[i].text = text
            gespraech[i].wartet = wartet
        } else {
            gespraech.append(Wortwechsel(vonNova: true, text: text, wartet: wartet))
        }
    }

    // ------------------------------------------------------------------ Auffrischen

    func ladeKalender() async {
        guard !beispiel else { return }
        termine = Kalender.shared.termineHeute()
        erinnerungen = await Kalender.shared.erinnerungenOffen()
    }

    func hakeAb(_ id: String) {
        guard let i = erinnerungen.firstIndex(where: { $0.id == id }) else { return }
        erinnerungen[i].erledigt.toggle()
        if !beispiel { Kalender.shared.hakeAb(id, erledigt: erinnerungen[i].erledigt) }
    }

    /// Läuft, solange die App sichtbar ist: der Kern antwortet sofort bei einer Änderung, sonst nach 20 Sekunden.
    func starte() {
        guard !beispiel, schleife == nil else { return }
        schleife = Task {
            await Kalender.shared.bitte()
            await ladeKalender()
            Meldungen.shared.melde()
            while !Task.isCancelled {
                do {
                    let begonnen = Date()
                    let s = try await Verbindung.hole("stand" + (marke.isEmpty ? "" : "?kenne=" + marke), als: KernStand.self, frist: 35)
                    uebernimm(s, begonnen: begonnen)
                } catch {
                    if Task.isCancelled { break }
                    verbunden = false
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }

    func halte() {
        schleife?.cancel()
        schleife = nil
        marke = ""
    }

    func frische() async {
        let begonnen = Date()
        guard !beispiel, let s = try? await Verbindung.hole("stand", als: KernStand.self) else { return }
        uebernimm(s, begonnen: begonnen)
    }

    private func uebernimm(_ s: KernStand, begonnen: Date) {
        verbunden = true
        marke = s.marke
        hausHinweis = s.haus_fehler
        let jetzt = Date()
        eben = eben.filter { jetzt.timeIntervalSince($0.value) < 4 }
        var neu: [Raum] = []
        for r in s.haus.raeume {
            var lampen: [Lampe] = []
            var info = "", meldet = false
            for g in r.geraete {
                switch g.art {
                case "light", "gruppe":
                    guard g.schaltbar else { continue }
                    var l = Lampe(id: g.id, kurz: kurz(g.name, raum: r.name), an: g.an, hell: g.helligkeit > 0 ? g.helligkeit : 100,
                                  rgb: Lampenfarben.rgb(g.licht), dimmbar: true, farbig: g.licht?.farbe ?? false, erreichbar: g.erreichbar)
                    if eben[g.id] != nil, let alt = lampe(g.id) { l.an = alt.an; l.hell = alt.hell; l.rgb = alt.rgb }
                    lampen.append(l)
                case "media_player":
                    guard g.schaltbar else { continue }
                    var l = Lampe(id: g.id, kurz: "TV · " + g.name, an: g.an, hell: 35, rgb: [0.36, 0.58, 1], tv: true, dimmbar: false, erreichbar: g.erreichbar)
                    if eben[g.id] != nil, let alt = lampe(g.id) { l.an = alt.an }
                    lampen.append(l)
                case "binary_sensor":
                    if g.an && (g.klasse == "motion" || g.klasse == "occupancy") { info = "Bewegung"; meldet = true }
                default:
                    break
                }
            }
            if info.isEmpty, let t = r.temperatur {
                info = String(format: "%.1f °C", t).replacingOccurrences(of: ".", with: ",")
            }
            guard !lampen.isEmpty else { continue }
            Welt.kuerze(&lampen)
            neu.append(Raum(name: r.name, info: info, meldet: meldet, lampen: lampen))
        }
        raeume = neu
        szenen = s.haus.szenen.prefix(16).map { Szene(id: $0.id, name: $0.name ?? "Szene", gilt: $0.id == s.haus.letzte_szene, raum: $0.raum ?? "") }
        // Waren die Aufträge nicht lesbar, bleibt die alte Liste stehen – und keine Meldung wird weggeräumt
        guard s.auftraege_fehler == nil else { return }
        auftraege = s.auftraege.map { a in
            let z: Auftrag.Zustand = a.status == "wartet" ? .frage : a.status == "laeuft" ? .laeuft : a.status == "fehler" ? .fehler : .fertig
            return Auftrag(id: a.id, pid: a.pid ?? "", titel: a.titel ?? "Auftrag", anteil: Double(a.prozent) / 100, zustand: z,
                           stand: a.stand ?? "", ergebnis: a.ergebnis ?? "",
                           frage: a.frage.flatMap { f in a.frage_id.map { Rueckfrage(id: $0, text: f.text, optionen: f.optionen) } },
                           restSekunden: a.rest_sekunden)
        }
        Live.shared.gleiche(auftraege)
        meldeImChat()
        // Nur Meldungen, die schon vor diesem Abruf da waren: eine ganz neue Rückfrage kennt dieser Stand vielleicht noch nicht
        Meldungen.shared.raeumeAuf(offen: Set(auftraege.filter { $0.zustand == .frage }.map { $0.id }), vor: begonnen)
    }

    /// Beginnen mehrere Lampen eines Raums mit demselben Wort („Ambientebeleuchtung Sofa“, „Ambientebeleuchtung Wohnwand“),
    /// genügt auf der Kachel der Rest („Sofa“, „Wohnwand“).
    static func kuerze(_ lampen: inout [Lampe]) {
        var erste: [String: Int] = [:]
        for l in lampen where !l.tv {
            let teile = l.kurz.split(separator: " ")
            if teile.count > 1 { erste[String(teile[0]), default: 0] += 1 }
        }
        for i in lampen.indices where !lampen[i].tv {
            let teile = lampen[i].kurz.split(separator: " ")
            if teile.count > 1, (erste[String(teile[0])] ?? 0) > 1 { lampen[i].kurz = teile.dropFirst().joined(separator: " ") }
        }
    }

    /// „Wohnen Decke“ im Raum Wohnen heißt auf der Kachel nur „Decke“.
    private func kurz(_ name: String, raum: String) -> String {
        let teile = name.split(separator: " ")
        if teile.count > 1, teile[0].lowercased() == raum.lowercased() { return teile.dropFirst().joined(separator: " ") }
        return name
    }

    // ------------------------------------------------------------------ Beispieldaten (Bildprobe)

    func szeneGiltImBeispiel(_ s: Szene) -> Bool {
        guard !s.hell.isEmpty else { return false }
        return lampen.allSatisfy { l in l.an == (s.hell[l.id] != nil) && (!l.an || l.hell == s.hell[l.id]) }
    }

    private func fuelleBeispiel() {
        let f = Lampenfarben.alle
        termine = [
            Termin(von: 600, bis: 660, titel: "Werkstatt", ort: "Reifenwechsel"),
            Termin(von: 810, bis: 870, titel: "Mittag mit Anna", ort: "Zuhause"),
            Termin(von: 1110, bis: 1200, titel: "Training", ort: "Sporttasche"),
        ]
        erinnerungen = [
            Erinnerung(id: "1", titel: "Paket abholen", bis: "bis 18:00"),
            Erinnerung(id: "2", titel: "Rechnung Stadtwerke überweisen"),
            Erinnerung(id: "3", titel: "Wasserfilter bestellen", erledigt: true),
        ]
        raeume = [
            Raum(name: "Wohnen", info: "Bewegung vor 2 Min", meldet: true, lampen: [
                Lampe(id: "decke", kurz: "Decke", an: true, hell: 70, rgb: f[1].rgb),
                Lampe(id: "sofa", kurz: "Ambientebeleuchtung Sofa", an: true, hell: 45, rgb: f[0].rgb, farbig: true),
                Lampe(id: "wand", kurz: "Ambientebeleuchtung Wohnwand", an: false, hell: 60, rgb: f[3].rgb, farbig: true),
                Lampe(id: "tv", kurz: "TV · Wohnzimmer", an: true, hell: 35, rgb: f[5].rgb, tv: true, dimmbar: false),
            ]),
            Raum(name: "Essen", lampen: [Lampe(id: "essen", kurz: "Essen", an: true, hell: 85, rgb: f[1].rgb)]),
            Raum(name: "Küche", lampen: [Lampe(id: "kueche", kurz: "Küche", an: false, hell: 100, rgb: f[2].rgb)]),
            Raum(name: "Schlafen", info: "19,5 °C", lampen: [
                Lampe(id: "sdecke", kurz: "Deckenlampe", an: false, hell: 50, rgb: f[1].rgb),
                Lampe(id: "go", kurz: "Go", an: false, hell: 30, rgb: f[5].rgb, farbig: true),
            ]),
        ]
        szenen = [
            Szene(id: "gemuetlich", name: "Gemütlich", hell: ["sofa": 40, "wand": 55, "essen": 30]),
            Szene(id: "besuch", name: "Besuch hell", hell: ["decke": 100, "sofa": 80, "wand": 80, "essen": 100, "kueche": 100]),
            Szene(id: "aus", name: "Alles aus"),
        ]
        auftraege = [
            Auftrag(id: "1", pid: "reise", titel: "Zugverbindung nach Hamburg", anteil: 0.62, zustand: .laeuft, stand: "Sitzplätze prüfen", restSekunden: 240),
            Auftrag(id: "2", pid: "auto", titel: "Winterreifen vergleichen", anteil: 0.75, zustand: .frage,
                    frage: Rueckfrage(id: "beispiel", text: "Drei Angebote gefunden. Darf es bis 600 € kosten?", optionen: ["Ja, bis 600 €", "Lieber günstiger"])),
        ]
        for r in raeume.indices { Welt.kuerze(&raeume[r].lampen) }
        wetter = "4°. Trocken bis 16 Uhr, danach Regen. Pack fürs Training die Jacke ein."
        verbunden = true
        if UserDefaults.standard.string(forKey: "ansicht") == "chat" {
            gespraech = [Wortwechsel(vonNova: false, text: "Fr 17 Uhr Pflanzen gießen"), Wortwechsel(vonNova: true, text: "Erinnerung: Freitag 17 Uhr: Pflanzen gießen"),
                         Wortwechsel(vonNova: false, text: "Licht im Wohnen aus"), Wortwechsel(vonNova: true, text: "Licht Wohnen aus")]
        }
    }
}
