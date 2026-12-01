// Fotos sortieren: jedes Foto und Video bekommt eine Kategorie und 4–5 Stichwörter (kleine Vorschaubilder gehen über den
// Nova-Server an Claude) und wird als KOPIE in einen Ordner in der Dateien-App gelegt: „Nova Fotos/Kategorie/Jahr/…“.
// Die Stichwörter stehen im Dateinamen und in „Stichwörter.csv“. In der Fotos-App wird nichts geändert oder gelöscht.
import SwiftUI
import Photos
import UniformTypeIdentifiers

/// Was zu einem Bild bekannt ist. „dateien“ ist gefüllt, sobald die Kopie im Zielordner liegt.
struct FotoOrt: Codable {
    var kategorie: String
    var stichworte: [String]
    var datum: Date?
    var dateien: [String]?              // Pfade ab „Nova Fotos“
}

/// Der gespeicherte Stand: schon Verschlagwortetes kostet kein zweites Mal Kontingent.
struct FotoSortStand: Codable {
    var ziel: Data?                     // Lesezeichen auf den gewählten Ordner
    var zielName = ""
    var bilder: [String: FotoOrt] = [:]
}

private struct StichAntwort: Decodable {
    struct Bild: Decodable { var nr: Int; var kategorie: String; var stichworte: [String] }
    var bilder: [Bild]
    var pause: String?
}

/// Dateiarbeit, bewusst außerhalb des Haupt-Threads.
enum FotoAblage {
    static let wurzelName = "Nova Fotos"
    private static let mindestFrei: Int64 = 1_000_000_000

    enum Fehler: LocalizedError {
        case keinOriginal, speicherVoll, unvollstaendig
        var errorDescription: String? {
            switch self {
            case .keinOriginal: return "Das Original ließ sich nicht finden."
            case .speicherVoll: return "Auf dem iPhone ist zu wenig Speicher frei (unter 1 GB). Schaff Platz und tippe auf „Weitermachen“."
            case .unvollstaendig: return "Die Kopie ist unvollständig."
            }
        }
    }

    static func ordner(aus lesezeichen: Data) -> URL? {
        var alt = false
        return try? URL(resolvingBookmarkData: lesezeichen, options: [], relativeTo: nil, bookmarkDataIsStale: &alt)
    }

    /// „Nova Fotos“ im gewählten Ordner (oder der Ordner selbst, wenn er schon so heißt).
    static func wurzel(in ordner: URL) -> URL {
        ordner.lastPathComponent == wurzelName ? ordner : ordner.appendingPathComponent(wurzelName, isDirectory: true)
    }

    static func lege(_ ordner: URL) async throws {
        var fehler: NSError?, innen: Error?
        NSFileCoordinator().coordinate(writingItemAt: ordner, options: [], error: &fehler) { u in
            do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) } catch { innen = error }
        }
        if let f = fehler ?? innen { throw f }
    }

    /// Die Originaldateien eines Bildes: die sichtbare Fassung, dazu ggf. die RAW-Datei und der bewegte Teil eines Live-Fotos.
    private static func quellen(_ bild: PHAsset) -> [PHAssetResource] {
        let alle = PHAssetResource.assetResources(for: bild)
        func erste(_ arten: [PHAssetResourceType]) -> PHAssetResource? {
            for art in arten { if let r = alle.first(where: { $0.type == art }) { return r } }
            return nil
        }
        if bild.mediaType == .video { return [erste([.fullSizeVideo, .video])].compactMap { $0 } }
        guard let haupt = erste([.fullSizePhoto, .photo]) else { return [] }
        var aus = [haupt]
        if let roh = erste([.alternatePhoto]) { aus.append(roh) }
        if bild.mediaSubtypes.contains(.photoLive), let film = erste([.fullSizePairedVideo, .pairedVideo]) { aus.append(film) }
        return aus
    }

    private static func name(_ roh: String) -> String {
        String(roh.map { "/\\:*?\"<>|\n\r".contains($0) ? "-" : $0 })
    }

    /// „2025-07-14_1830_Hund-Wiese-Spielen-Sommer“, kurz genug für jedes Dateisystem.
    static func stamm(_ ort: FotoOrt) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmm"
        var s = ort.datum.map { f.string(from: $0) } ?? "ohne-Datum"
        var trenner = "_"
        for w in ort.stichworte {
            let neu = s + trenner + name(w).replacingOccurrences(of: " ", with: "-")
            if neu.utf8.count > 150 { break }
            s = neu
            trenner = "-"
        }
        return s
    }

    private static func belegt(_ u: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: u.path)
            || fm.fileExists(atPath: u.deletingLastPathComponent().appendingPathComponent("." + u.lastPathComponent + ".icloud").path)
    }

    private static func hole(_ quelle: PHAssetResource, nach ziel: URL) async throws {
        let wahl = PHAssetResourceRequestOptions()
        wahl.isNetworkAccessAllowed = true                  // liegt das Original nur in iCloud, wird es geholt
        try await withCheckedThrowingContinuation { (weiter: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: quelle, toFile: ziel, options: wahl) { f in
                if let f { weiter.resume(throwing: f) } else { weiter.resume() }
            }
        }
    }

    /// Kopiert ein Bild in „Kategorie/Jahr“. Vorhandenes wird nie überschrieben. Gibt die Pfade ab „Nova Fotos“ zurück.
    static func kopiere(_ bild: PHAsset, _ ort: FotoOrt, nach wurzel: URL) async throws -> [String] {
        let werte = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let frei = werte?.volumeAvailableCapacityForImportantUsage, frei < mindestFrei { throw Fehler.speicherVoll }
        let teile = quellen(bild)
        guard !teile.isEmpty else { throw Fehler.keinOriginal }
        let jahr = ort.datum.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "ohne Datum"
        let unter = name(ort.kategorie) + "/" + jahr
        let ordner = wurzel.appendingPathComponent(unter, isDirectory: true)
        try await lege(ordner)
        let fm = FileManager.default
        var endungen: [String] = []
        for t in teile {
            var e = (t.originalFilename as NSString).pathExtension.lowercased()
            if e.isEmpty { e = bild.mediaType == .video ? "mov" : "jpg" }
            while endungen.contains(e) { e = "2." + e }
            endungen.append(e)
        }
        // Ein Name, unter dem noch keine der Dateien liegt
        let grund = stamm(ort)
        var frei = grund, n = 2
        while endungen.contains(where: { belegt(ordner.appendingPathComponent(frei + "." + $0)) }) { frei = "\(grund)_\(n)"; n += 1 }
        var neu: [URL] = []
        do {
            for (t, e) in zip(teile, endungen) {
                let zwischen = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + e)
                defer { try? fm.removeItem(at: zwischen) }
                try await hole(t, nach: zwischen)
                let ziel = ordner.appendingPathComponent(frei + "." + e)
                var fehler: NSError?, innen: Error?
                NSFileCoordinator().coordinate(writingItemAt: ziel, options: [], error: &fehler) { u in
                    do {
                        guard !fm.fileExists(atPath: u.path) else { throw CocoaError(.fileWriteFileExists) }
                        neu.append(u)
                        try fm.copyItem(at: zwischen, to: u)
                        let soll = try zwischen.resourceValues(forKeys: [.fileSizeKey]).fileSize
                        let ist = try URL(fileURLWithPath: u.path).resourceValues(forKeys: [.fileSizeKey]).fileSize
                        if soll != ist { throw Fehler.unvollstaendig }
                    } catch { innen = error }
                }
                if let f = fehler ?? innen { throw f }
            }
        } catch {
            neu.forEach { try? fm.removeItem(at: $0) }      // nur die eben angelegten, halbe Kopien
            throw error
        }
        return endungen.map { unter + "/" + frei + "." + $0 }
    }

    /// Die Übersicht aller Kopien als Tabelle (öffnet sich auch in Excel und Numbers).
    /// Tabellenzelle entschärfen: Text, der mit = + - @ oder Tab beginnt, würde Excel/Numbers als Formel lesen.
    static func zelle(_ t: String) -> String {
        guard let erstes = t.first, "=+-@\t\r".contains(erstes) else { return t }
        return "'" + t
    }

    static func schreibeListe(_ bilder: [FotoOrt], nach wurzel: URL) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "dd.MM.yyyy HH:mm"
        var zeilen: [String] = []
        for o in bilder {
            let wann: String = o.datum.map { f.string(from: $0) } ?? ""
            for datei in o.dateien ?? [] {
                let felder: [String] = [datei, o.kategorie, wann, o.stichworte.joined(separator: ", ")]
                zeilen.append(felder.map { "\"" + Self.zelle($0).replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ";"))
            }
        }
        zeilen.sort()
        let text = "\u{FEFF}Datei;Kategorie;Aufgenommen;Stichwörter\r\n" + zeilen.joined(separator: "\r\n") + "\r\n"
        var fehler: NSError?
        NSFileCoordinator().coordinate(writingItemAt: wurzel.appendingPathComponent("Stichwörter.csv"), options: .forReplacing, error: &fehler) { u in
            try? Data(text.utf8).write(to: u, options: .atomic)
        }
    }
}

@MainActor @Observable
final class FotoSortierung {
    enum Lage { case start, laeuft, fertig, abgelehnt }
    private static let paketGroesse = 20
    var lage = Lage.start
    var stand = FotoSortStand()
    var erledigt = 0
    var gesamt = 0
    var offen = 0                                            // diesmal nicht geschafft
    var nurAuswahl = false
    var hinweis: String?
    @ObservationIgnored private var lauf: Task<Void, Never>?
    @ObservationIgnored private var fehlerInFolge = 0
    @ObservationIgnored private var geladen = false

    var kopiert: Int { stand.bilder.values.filter { $0.dateien != nil }.count }

    func lade() {
        guard !geladen else { return }
        geladen = true
        if let alt = Ablage.lies("fotosort", als: FotoSortStand.self) { stand = alt }
    }

    private func sichere() { Ablage.schreib("fotosort", stand) }

    /// Neuer Zielordner: Stichwörter bleiben, kopiert wird dorthin neu.
    func waehleZiel(_ url: URL) {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        do {
            let lz = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            let vorher = stand.ziel.flatMap(FotoAblage.ordner(aus:))
            if vorher.map({ FotoAblage.wurzel(in: $0).standardizedFileURL.path }) != FotoAblage.wurzel(in: url).standardizedFileURL.path {
                for id in stand.bilder.keys { stand.bilder[id]?.dateien = nil }
            }
            stand.ziel = lz
            let n = url.lastPathComponent
            stand.zielName = n.hasPrefix("com~apple~CloudDocs") || n == "Mobile Documents" ? "iCloud Drive" : n
            hinweis = nil
            sichere()
        } catch {
            hinweis = "Diesen Ordner kann Nova nicht nutzen: \(error.localizedDescription)"
        }
    }

    func starte(hoechstens: Int?) {
        lauf?.cancel()
        erledigt = 0; gesamt = 0; offen = 0; hinweis = nil; fehlerInFolge = 0
        lage = .laeuft
        lauf = Task { await sortiere(hoechstens) }
    }

    func halte() {
        guard lage == .laeuft else { return }
        lauf?.cancel()
        lage = .fertig
        sichere()
    }

    private func sortiere(_ hoechstens: Int?) async {
        let recht = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard !Task.isCancelled else { return }
        guard recht == .authorized || recht == .limited else { lage = .abgelehnt; return }
        nurAuswahl = recht == .limited
        guard let ziel = stand.ziel.flatMap(FotoAblage.ordner(aus:)) else {
            hinweis = "Der Ordner ist nicht mehr erreichbar. Wähle ihn neu."
            lage = .fertig
            return
        }
        let zugriff = ziel.startAccessingSecurityScopedResource()
        defer { if zugriff { ziel.stopAccessingSecurityScopedResource() } }
        let wurzel = FotoAblage.wurzel(in: ziel)
        if !FileManager.default.fileExists(atPath: wurzel.path) {       // Ordner neu oder gelöscht: alles wieder kopieren
            for id in stand.bilder.keys { stand.bilder[id]?.dateien = nil }
        }
        do { try await FotoAblage.lege(wurzel) } catch {
            hinweis = "Der Ordner lässt sich nicht anlegen: \(error.localizedDescription)"
            lage = .fertig
            return
        }
        let alle = FotoArbeit.bilder(nurBildschirm: false)
        var dran = alle.filter { stand.bilder[$0.localIdentifier]?.dateien == nil }
        if let n = hoechstens { dran = Array(dran.prefix(n)) }
        gesamt = hoechstens == nil ? alle.count : dran.count
        erledigt = gesamt - dran.count

        // Zuerst alles kopieren, was schon Stichwörter hat (kostet kein Kontingent)
        var weiter = await kopiere(dran.filter { stand.bilder[$0.localIdentifier] != nil }, wurzel)
        var paket: [(bild: PHAsset, daten: Data)] = []
        for bild in dran where stand.bilder[bild.localIdentifier] == nil {
            guard weiter, !Task.isCancelled else { break }
            let daten = await FotoArbeit.vorschau(bild)
            guard !Task.isCancelled else { return }
            guard let daten else { offen += 1; continue }
            paket.append((bild, daten))
            if paket.count == Self.paketGroesse {
                weiter = await verschlagworte(paket, wurzel)
                paket = []
            }
        }
        if weiter && !paket.isEmpty && !Task.isCancelled { _ = await verschlagworte(paket, wurzel) }
        guard !Task.isCancelled else { return }
        sichere()
        lage = .fertig
    }

    /// false = hier aufhören (Grund steht in „hinweis“).
    private func kopiere(_ bilder: [PHAsset], _ wurzel: URL) async -> Bool {
        var neu = 0
        defer {
            if neu > 0 { FotoAblage.schreibeListe(Array(stand.bilder.values), nach: wurzel); sichere() }
        }
        for bild in bilder {
            guard !Task.isCancelled else { return false }
            let id = bild.localIdentifier
            guard let ort = stand.bilder[id] else { continue }
            do {
                let dateien = try await FotoAblage.kopiere(bild, ort, nach: wurzel)
                stand.bilder[id]?.dateien = dateien          // auch bei „Anhalten“ merken: die Kopie liegt schon da
                neu += 1
                if neu % 10 == 0 { sichere() }
                if Task.isCancelled { sichere(); return false }
                erledigt += 1
                fehlerInFolge = 0
            } catch FotoAblage.Fehler.speicherVoll {
                hinweis = FotoAblage.Fehler.speicherVoll.errorDescription
                return false
            } catch {
                guard !Task.isCancelled else { return false }
                offen += 1
                fehlerInFolge += 1
                if fehlerInFolge >= 5 {
                    hinweis = "Das Kopieren klappt gerade nicht: \(error.localizedDescription) Prüfe Netz und Speicher, dann „Weitermachen“."
                    return false
                }
            }
        }
        return true
    }

    /// Ein Paket an Nova, danach gleich kopieren. false = hier aufhören.
    private func verschlagworte(_ paket: [(bild: PHAsset, daten: Data)], _ wurzel: URL) async -> Bool {
        var versuche = 0
        while !Task.isCancelled {
            do {
                let a = try await Dienst.shared.schicke("/api/fotos/stichworte",
                    ["bilder": paket.map { $0.daten.base64EncodedString() }], als: StichAntwort.self, frist: 200)
                guard !Task.isCancelled else { return false }
                var fertige: [PHAsset] = []
                for t in a.bilder where paket.indices.contains(t.nr - 1) {
                    let bild = paket[t.nr - 1].bild
                    stand.bilder[bild.localIdentifier] = FotoOrt(kategorie: t.kategorie, stichworte: t.stichworte, datum: bild.creationDate)
                    fertige.append(bild)
                }
                offen += paket.count - fertige.count
                sichere()
                let gut = await kopiere(fertige, wurzel)
                if let p = a.pause { hinweis = p; return false }
                return gut
            } catch DienstFehler.status(422, _) {            // Paket abgelehnt: halbieren, bis das eine Bild übrig ist
                if paket.count > 1 {
                    let mitte = paket.count / 2
                    guard await verschlagworte(Array(paket[..<mitte]), wurzel) else { return false }
                    return await verschlagworte(Array(paket[mitte...]), wurzel)
                }
                let bild = paket[0].bild                     // damit trotzdem jedes Bild im Ordner landet
                stand.bilder[bild.localIdentifier] = FotoOrt(kategorie: "Sonstiges", stichworte: ["nicht-erkannt"], datum: bild.creationDate)
                return await kopiere([bild], wurzel)
            } catch DienstFehler.status(409, _) where versuche < 36 {   // das vorige Paket läuft noch
                versuche += 1
                try? await Task.sleep(for: .seconds(5))
            } catch DienstFehler.status(503, _) {
                hinweis = "Nova hat zu lange gebraucht. Tippe auf „Weitermachen“."
                return false
            } catch {
                if !Task.isCancelled {
                    hinweis = (error as? DienstFehler)?.errorDescription ?? "Die Verbindung zu Nova ist weg. Tippe auf „Weitermachen“."
                }
                return false
            }
        }
        return false
    }
}

struct FotoSortierenAnsicht: View {
    @Environment(\.openURL) private var oeffne
    @State private var sortierung = FotoSortierung()
    @State private var auswahl = false

    private var laeuft: Bool { sortierung.lage == .laeuft }

    var body: some View {
        List {
            Section {
                Text("Jedes Foto und Video bekommt 4–5 Stichwörter und wird in „Nova Fotos“ nach Thema und Jahr kopiert. Deine Fotos-App bleibt unverändert.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } footer: {
                Text("Dafür gehen kleine Vorschaubilder aller Fotos, auch privater, über deinen Nova-Server an Claude. Ausgeblendete Fotos bleiben außen vor.")
            }
            Section {
                Button { auswahl = true } label: {
                    Label(sortierung.stand.ziel == nil ? "Ordner wählen" : "In: \(sortierung.stand.zielName)", systemImage: "folder.fill")
                }
                .disabled(laeuft)
            } footer: {
                Text("Zum Beispiel „iCloud Drive“ oder ein USB-Stick. Die Kopien brauchen ungefähr so viel Platz wie deine Galerie. Prüfe vorher, ob dort genug frei ist.")
            }
            Section {
                if laeuft {
                    ProgressView(value: Double(min(sortierung.erledigt, sortierung.gesamt)), total: Double(max(sortierung.gesamt, 1)))
                    Text("\(sortierung.erledigt) von \(sortierung.gesamt) einsortiert. Lass diese Seite offen.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Anhalten") { sortierung.halte() }
                } else {
                    Button { sortierung.starte(hoechstens: 40) } label: { Label("Probe mit 40 Bildern", systemImage: "eye") }
                    Button { sortierung.starte(hoechstens: nil) } label: {
                        Label(sortierung.kopiert > 0 ? "Weitermachen (alle)" : "Alle sortieren", systemImage: "sparkles.rectangle.stack")
                    }
                }
            }
            .disabled(sortierung.stand.ziel == nil)
            Section {
                if sortierung.lage == .fertig {
                    Text("\(sortierung.erledigt) von \(sortierung.gesamt) einsortiert." + (sortierung.offen > 0 ? " Nicht geschafft: \(sortierung.offen) (nochmal starten)." : ""))
                }
                if sortierung.kopiert > 0 { Text("Insgesamt im Ordner: \(sortierung.kopiert)").foregroundStyle(.secondary) }
                if let h = sortierung.hinweis { Text(h).foregroundStyle(.orange) }
                if sortierung.lage == .abgelehnt { Text("Nova darf nicht auf deine Fotos zugreifen.").foregroundStyle(.orange) }
                if sortierung.nurAuswahl {
                    Text("Nova sieht nur die Fotos, die du freigegeben hast. Für alle: „Voller Zugriff“ erlauben.").foregroundStyle(.orange)
                }
                if sortierung.lage == .abgelehnt || sortierung.nurAuswahl {
                    Button("iOS-Einstellungen öffnen") {
                        if let u = URL(string: UIApplication.openSettingsURLString) { oeffne(u) }
                    }
                }
            }
        }
        .navigationTitle("Fotos sortieren")
        .fileImporter(isPresented: $auswahl, allowedContentTypes: [.folder]) { r in
            switch r {
            case .success(let url): sortierung.waehleZiel(url)
            case .failure(let e): sortierung.hinweis = e.localizedDescription
            }
        }
        .onAppear { sortierung.lade() }
        .onChange(of: sortierung.lage) { UIApplication.shared.isIdleTimerDisabled = laeuft }   // Bildschirm bleibt beim Sortieren an
        .onDisappear { sortierung.halte(); UIApplication.shared.isIdleTimerDisabled = false }
    }
}
