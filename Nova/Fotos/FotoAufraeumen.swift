// Fotos aufräumen: zu Schlagwörtern passende Bilder finden – auch ohne das Wort im Bild. Dafür gehen kleine Vorschaubilder
// (ohne Aufnahmeort und andere Zusatzdaten) über den Nova-Server an Claude; Bastis Entscheidung vom 01.12.2026: alle Bilder.
// Bildschirmfotos mit dem Wort im Text erkennt das iPhone selbst. Gelöscht wird nur, was ausgewählt ist – nach der Rückfrage von iOS.
import SwiftUI
import Photos
import Vision

/// Ein Fund, so wie er auf dem iPhone gespeichert wird.
struct FotoFund: Codable, Identifiable, Hashable {
    var id: String
    var wort: String
    var grund: String
    var sicher: Bool
}

/// Der Stand einer Suche: „Weitersuchen“ prüft nichts doppelt (spart Kontingent).
struct FotoStand: Codable {
    var begriffe: [String] = []
    var geprueft: Set<String> = []
    var funde: [FotoFund] = []
    var gewaehlt: Set<String> = []
}

struct FotoTreffer: Identifiable {
    let bild: PHAsset
    let fund: FotoFund
    var id: String { fund.id }
}

private struct FotoAntwort: Decodable {
    struct Treffer: Decodable { var nr: Int; var wort: String; var grund: String; var sicher: Bool }
    var treffer: [Treffer]
    var pause: String?
}

/// Die Arbeit an der Fotomediathek, bewusst außerhalb des Haupt-Threads.
enum FotoArbeit {
    private static let reihe = DispatchQueue(label: "de.basti.nova.bildtext", qos: .userInitiated)

    private static let kante: CGFloat = 640                 // längste Seite der Vorschau, die an Nova geht

    /// Alle Fotos und Videos (oder nur Bildschirmfotos), neueste zuerst.
    static func bilder(nurBildschirm: Bool) -> [PHAsset] {
        let wahl = PHFetchOptions()
        wahl.predicate = nurBildschirm
            ? NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
            : NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        wahl.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fund = PHAsset.fetchAssets(with: wahl)
        return fund.objects(at: IndexSet(integersIn: 0..<fund.count))
    }

    /// Kleines JPEG zum Prüfen (bei Videos das Vorschaubild); neu gezeichnet, daher ohne Aufnahmeort und Zusatzdaten.
    static func vorschau(_ bild: PHAsset) async -> Data? {
        await withCheckedContinuation { weiter in
            reihe.async { weiter.resume(returning: autoreleasepool { klein(bild) }) }
        }
    }

    private static func klein(_ bild: PHAsset) -> Data? {
        let wahl = PHImageRequestOptions()
        wahl.isSynchronous = true
        wahl.isNetworkAccessAllowed = true
        wahl.deliveryMode = .highQualityFormat
        wahl.resizeMode = .fast
        var roh: UIImage?
        PHImageManager.default().requestImage(for: bild, targetSize: CGSize(width: kante, height: kante), contentMode: .aspectFit, options: wahl) { b, _ in
            roh = b
        }
        guard let roh, roh.size.width > 0, roh.size.height > 0 else { return nil }
        let breite = roh.size.width * roh.scale, hoehe = roh.size.height * roh.scale
        let faktor = min(1, kante / max(breite, hoehe))
        let ziel = CGSize(width: max(1, (breite * faktor).rounded()), height: max(1, (hoehe * faktor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: ziel, format: format).jpegData(withCompressionQuality: 0.6) { _ in
            roh.draw(in: CGRect(origin: .zero, size: ziel))
        }
    }

    /// Der Text im Bild; nil, wenn sich das Bild nicht laden oder lesen lässt.
    static func text(in bild: PHAsset) async -> String? {
        await withCheckedContinuation { weiter in
            reihe.async { weiter.resume(returning: autoreleasepool { lies(bild) }) }
        }
    }

    private static func lies(_ bild: PHAsset) -> String? {
        let wahl = PHImageRequestOptions()
        wahl.isSynchronous = true
        wahl.isNetworkAccessAllowed = true                  // liegt das Original nur in iCloud, wird es geholt
        var daten: Data?
        var drehung = CGImagePropertyOrientation.up
        PHImageManager.default().requestImageDataAndOrientation(for: bild, options: wahl) { d, _, o, _ in
            daten = d
            drehung = o
        }
        guard let daten else { return nil }
        let anfrage = VNRecognizeTextRequest()
        anfrage.recognitionLevel = .accurate
        anfrage.usesLanguageCorrection = false              // Namen wie „Termius“ nicht „verbessern“
        anfrage.recognitionLanguages = ["de-DE", "en-US"]
        do { try VNImageRequestHandler(data: daten, orientation: drehung).perform([anfrage]) } catch { return nil }
        return (anfrage.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// iOS fragt dabei selbst noch einmal nach; die Bilder landen in „Zuletzt gelöscht“.
    static func loesche(_ bilder: [PHAsset]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(bilder as NSArray)
        }
    }
}

@MainActor @Observable
final class FotoSuche {
    enum Lage { case start, sucht, fertig, abgelehnt }
    private static let paketGroesse = 20
    var lage = Lage.start
    var stand = FotoStand()
    var treffer: [FotoTreffer] = []
    var geprueft = 0
    var gesamt = 0
    var unlesbar = 0
    var nurAuswahl = false                                   // iOS gibt nur ausgewählte Fotos frei
    var hinweis: String?                                     // warum die Suche vorzeitig endete
    var meldung: String?
    @ObservationIgnored private var lauf: Task<Void, Never>?

    /// Den gespeicherten Stand zeigen.
    func lade() {
        guard lage == .start, let alt = Ablage.lies("fotos", als: FotoStand.self) else { return }
        stand = alt
        zeigeFunde()
    }

    func starte(_ begriffe: [String], nurBildschirm: Bool) {
        lauf?.cancel()
        if stand.begriffe != begriffe { stand = FotoStand(begriffe: begriffe); treffer = [] }
        geprueft = 0; gesamt = 0; unlesbar = 0; hinweis = nil; meldung = nil
        lage = .sucht
        lauf = Task { await suche(nurBildschirm) }
    }

    func vonVorn(_ begriffe: [String], nurBildschirm: Bool) {
        stand = FotoStand()
        treffer = []
        starte(begriffe, nurBildschirm: nurBildschirm)
    }

    func halte() {
        guard lage == .sucht else { return }
        lauf?.cancel()
        lage = .fertig
        sichere()
    }

    func wechsle(_ id: String) {
        if stand.gewaehlt.contains(id) { stand.gewaehlt.remove(id) } else { stand.gewaehlt.insert(id) }
        sichere()
    }

    func waehle(_ ids: [String], an: Bool) {
        if an { stand.gewaehlt.formUnion(ids) } else { stand.gewaehlt.subtract(ids) }
        sichere()
    }

    /// Ausgewählt und auch sichtbar – nur das wird gelöscht.
    var zumLoeschen: [FotoTreffer] { treffer.filter { stand.gewaehlt.contains($0.id) } }

    private func sichere() { Ablage.schreib("fotos", stand) }

    private func zeigeFunde() {
        let recht = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard recht == .authorized || recht == .limited else { return }
        let fund = PHAsset.fetchAssets(withLocalIdentifiers: stand.funde.map { $0.id }, options: nil)
        var da: [String: PHAsset] = [:]
        for i in 0..<fund.count { da[fund.object(at: i).localIdentifier] = fund.object(at: i) }
        treffer = stand.funde.compactMap { f in da[f.id].map { FotoTreffer(bild: $0, fund: f) } }
    }

    private func merke(_ bild: PHAsset, wort: String, grund: String, sicher: Bool) {
        let id = bild.localIdentifier
        guard !stand.funde.contains(where: { $0.id == id }) else { return }
        let f = FotoFund(id: id, wort: wort, grund: grund, sicher: sicher)
        stand.funde.append(f)
        treffer.append(FotoTreffer(bild: bild, fund: f))
        if sicher { stand.gewaehlt.insert(id) }
    }

    private func suche(_ nurBildschirm: Bool) async {
        let recht = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard !Task.isCancelled else { return }
        guard recht == .authorized || recht == .limited else { lage = .abgelehnt; return }
        nurAuswahl = recht == .limited
        zeigeFunde()
        let alle = FotoArbeit.bilder(nurBildschirm: nurBildschirm)
        let offen = alle.filter { !stand.geprueft.contains($0.localIdentifier) }
        gesamt = alle.count
        geprueft = alle.count - offen.count
        var paket: [(bild: PHAsset, daten: Data)] = []
        for bild in offen {
            if bild.mediaSubtypes.contains(.photoScreenshot), let text = await FotoArbeit.text(in: bild),
               let wort = stand.begriffe.first(where: { text.localizedCaseInsensitiveContains($0) }) {
                guard !Task.isCancelled else { return }
                merke(bild, wort: wort, grund: "Wort steht im Bild", sicher: true)   // erkennt das iPhone selbst
                stand.geprueft.insert(bild.localIdentifier)
                geprueft += 1
                continue
            }
            let daten = await FotoArbeit.vorschau(bild)
            guard !Task.isCancelled else { return }
            guard let daten else { unlesbar += 1; geprueft += 1; continue }
            paket.append((bild, daten))
            if paket.count == Self.paketGroesse {
                let weiter = await pruefe(paket)
                guard !Task.isCancelled else { return }
                paket = []
                if !weiter { break }
            }
        }
        if !paket.isEmpty && hinweis == nil { _ = await pruefe(paket) }
        guard !Task.isCancelled else { return }
        sichere()
        lage = .fertig
    }

    /// Ein Paket an Nova. false = Suche hier beenden (Grund steht in „hinweis“).
    private func pruefe(_ paket: [(bild: PHAsset, daten: Data)]) async -> Bool {
        var versuche = 0
        while !Task.isCancelled {
            do {
                let a = try await Dienst.shared.schicke("/api/fotos/pruefen",
                    ["begriffe": stand.begriffe, "bilder": paket.map { $0.daten.base64EncodedString() }], als: FotoAntwort.self, frist: 200)
                guard !Task.isCancelled else { return false }
                for t in a.treffer where paket.indices.contains(t.nr - 1) {
                    merke(paket[t.nr - 1].bild, wort: t.wort, grund: t.grund, sicher: t.sicher)
                }
                for p in paket { stand.geprueft.insert(p.bild.localIdentifier) }
                geprueft += paket.count
                sichere()
                if let p = a.pause { hinweis = p; return false }
                return true
            } catch DienstFehler.status(422, _) {            // Paket abgelehnt: halbieren, bis das eine Bild übrig ist
                guard paket.count > 1 else { unlesbar += 1; geprueft += 1; return true }
                let mitte = paket.count / 2
                guard await pruefe(Array(paket[..<mitte])) else { return false }
                return await pruefe(Array(paket[mitte...]))
            } catch DienstFehler.status(409, _) where versuche < 36 {   // das vorige Paket läuft noch
                versuche += 1
                try? await Task.sleep(for: .seconds(5))
            } catch {
                if !Task.isCancelled {
                    hinweis = (error as? DienstFehler)?.errorDescription ?? "Die Verbindung zu Nova ist weg. Tippe auf „Weitersuchen“."
                }
                return false
            }
        }
        return false
    }

    func loesche() async {
        let weg = zumLoeschen
        guard !weg.isEmpty else { return }
        meldung = nil
        do {
            try await FotoArbeit.loesche(weg.map { $0.bild })
            let ids = Set(weg.map { $0.id })
            treffer.removeAll { ids.contains($0.id) }
            stand.funde.removeAll { ids.contains($0.id) }
            stand.gewaehlt.subtract(ids)
            sichere()
            let wieviel = ids.count == 1 ? "1 Bild" : "\(ids.count) Bilder"
            meldung = "\(wieviel) gelöscht. Wiederherstellen geht in Fotos unter „Zuletzt gelöscht“ (30 Tage)."
        } catch {
            meldung = "Nichts gelöscht."
        }
    }
}

struct FotoAufraeumenAnsicht: View {
    @Environment(\.openURL) private var oeffne
    @AppStorage("fotoSchlagworte") private var eingabe = "Termius"
    @AppStorage("fotoNurBildschirm") private var nurBildschirm = false
    @State private var suche = FotoSuche()
    @State private var gross: FotoTreffer?

    private var begriffe: [String] {
        eingabe.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var kannWeiter: Bool { suche.stand.begriffe == begriffe && !suche.stand.geprueft.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Nenne Schlagwörter. Nova findet passende Bilder, auch ohne das Wort. Dafür gehen kleine Vorschaubilder aller geprüften Fotos, auch privater, über deinen Nova-Server an Claude. Gelöscht wird erst, wenn du es bestätigst.")
                    .font(.subheadline).foregroundStyle(.secondary)
                TextField("Schlagwörter, mit Komma getrennt", text: $eingabe)
                    .autocorrectionDisabled()
                    .padding(14).background(.white.opacity(0.08), in: .rect(cornerRadius: 14))
                    .disabled(suche.lage == .sucht)
                Picker("Was prüfen", selection: $nurBildschirm) {
                    Text("Ganze Galerie").tag(false)
                    Text("Nur Bildschirmfotos").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(suche.lage == .sucht)
                suchStand
                gruppe("Passt", suche.treffer.filter { $0.fund.sicher })
                gruppe("Vielleicht", suche.treffer.filter { !$0.fund.sicher })
            }
            .padding(16)
        }
        .navigationTitle("Fotos aufräumen")
        .safeAreaInset(edge: .bottom) {
            if suche.lage != .sucht && !suche.treffer.isEmpty { loeschKnopf }
        }
        .sheet(item: $gross) { t in grossAnsicht(t) }
        .onAppear { suche.lade() }
        .onChange(of: suche.lage) { UIApplication.shared.isIdleTimerDisabled = suche.lage == .sucht }   // Bildschirm bleibt beim Suchen an
        .onDisappear { suche.halte(); UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var loeschKnopf: some View {
        let n = suche.zumLoeschen.count
        return Button(role: .destructive) { Task { await suche.loesche() } } label: {
            Label(n == 1 ? "1 Bild löschen" : "\(n) Bilder löschen", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent).tint(.red).controlSize(.large)
        .disabled(n == 0)
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    @ViewBuilder private var suchStand: some View {
        if suche.lage == .sucht {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(min(suche.geprueft, suche.gesamt)), total: Double(max(suche.gesamt, 1)))
                Text("\(suche.geprueft) von \(suche.gesamt) geprüft · \(suche.treffer.count) Treffer. Lass diese Seite offen.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Anhalten") { suche.halte() }.buttonStyle(.glass)
            }
        } else {
            Button { suche.starte(begriffe, nurBildschirm: nurBildschirm) } label: {
                Label(kannWeiter ? "Weitersuchen" : "Suchen", systemImage: "sparkle.magnifyingglass").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.large).tint(.blue)
            .disabled(begriffe.isEmpty)
            if kannWeiter {
                Button("Von vorn prüfen") { suche.vonVorn(begriffe, nurBildschirm: nurBildschirm) }.buttonStyle(.glass)
            }
        }
        if suche.lage == .abgelehnt {
            Text("Nova darf nicht auf deine Fotos zugreifen.").foregroundStyle(.orange)
            einstellungenKnopf
        }
        if let h = suche.hinweis { Text(h).font(.subheadline).foregroundStyle(.orange) }
        if suche.lage == .fertig {
            Text(ergebnis).font(.footnote).foregroundStyle(.secondary)
        }
        if suche.nurAuswahl {
            Text("Nova sieht nur die Fotos, die du freigegeben hast. Für alle: „Voller Zugriff“ erlauben.")
                .font(.footnote).foregroundStyle(.orange)
            einstellungenKnopf
        }
        if let m = suche.meldung { Text(m).font(.subheadline.weight(.semibold)) }
    }

    private var einstellungenKnopf: some View {
        Button("iOS-Einstellungen öffnen") {
            if let u = URL(string: UIApplication.openSettingsURLString) { oeffne(u) }
        }
        .buttonStyle(.glass)
    }

    private var ergebnis: String {
        var t = "\(suche.geprueft) von \(suche.gesamt) geprüft."
        if suche.unlesbar > 0 { t += " Nicht prüfbar: \(suche.unlesbar)." }
        if suche.treffer.isEmpty { t += " Keine Treffer offen." }
        return t
    }

    @ViewBuilder private func gruppe(_ name: String, _ liste: [FotoTreffer]) -> some View {
        if !liste.isEmpty {
            let ids = liste.map { $0.id }
            let alleAn = ids.allSatisfy { suche.stand.gewaehlt.contains($0) }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(name) (\(liste.count))").font(.headline)
                    Spacer()
                    Button(alleAn ? "Keine" : "Alle") { suche.waehle(ids, an: !alleAn) }
                }
                Text("Tippen wählt an oder ab. Die Lupe zeigt das Bild groß.").font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(liste) { t in kachel(t) }
                }
            }
        }
    }

    private func kachel(_ t: FotoTreffer) -> some View {
        let an = suche.stand.gewaehlt.contains(t.id)
        return VStack(spacing: 4) {
            Button { suche.wechsle(t.id) } label: {
                FotoVorschau(bild: t.bild)
                    .aspectRatio(0.75, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .opacity(an ? 1 : 0.55)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: an ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(.white, an ? Color.blue : Color.black.opacity(0.4)).padding(6)
                    }
                    .overlay(alignment: .topLeading) {
                        if t.bild.mediaType == .video {
                            Image(systemName: "video.fill").font(.caption).foregroundStyle(.white).shadow(radius: 3).padding(8)
                        }
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Treffer \(t.fund.wort): \(t.fund.grund)")
            .accessibilityAddTraits(an ? .isSelected : [])
            .overlay(alignment: .bottomTrailing) {
                Button { gross = t } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).padding(4)
                    .accessibilityLabel("Groß ansehen")
            }
            Text(t.fund.grund.isEmpty ? t.fund.wort : t.fund.grund)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
        }
    }

    private func grossAnsicht(_ t: FotoTreffer) -> some View {
        NavigationStack {
            VStack(spacing: 8) {
                FotoVorschau(bild: t.bild, gross: true)
                if t.bild.mediaType == .video {
                    Text("Video: Geprüft wurde nur das Vorschaubild.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .navigationTitle(t.fund.wort)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(suche.stand.gewaehlt.contains(t.id) ? "Behalten" : "Zum Löschen") { suche.wechsle(t.id); gross = nil }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { gross = nil } }
            }
        }
    }
}

private struct FotoVorschau: View {
    let bild: PHAsset
    var gross = false
    @State private var ansicht: UIImage?

    var body: some View {
        Color.white.opacity(0.06)
            .overlay {
                if let ansicht { Image(uiImage: ansicht).resizable().aspectRatio(contentMode: gross ? .fit : .fill) }
                else { ProgressView() }
            }
            .clipped()
            .onAppear(perform: lade)
    }

    private func lade() {
        let wahl = PHImageRequestOptions()
        wahl.isNetworkAccessAllowed = true
        wahl.deliveryMode = .opportunistic
        let ziel = gross ? CGSize(width: 1600, height: 3200) : CGSize(width: 360, height: 600)
        PHImageManager.default().requestImage(for: bild, targetSize: ziel, contentMode: gross ? .aspectFit : .aspectFill, options: wahl) { neu, _ in
            if let neu { Task { @MainActor in ansicht = neu } }
        }
    }
}
