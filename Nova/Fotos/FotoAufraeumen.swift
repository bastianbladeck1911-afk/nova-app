// Fotos aufräumen: liest auf dem iPhone den Text in den Bildschirmfotos, zeigt die Treffer und löscht nur,
// was ausgewählt ist – erst nach der Rückfrage von iOS. Weder Bilder noch erkannter Text gehen an den Nova-Server.
import SwiftUI
import Photos
import Vision

struct FotoTreffer: Identifiable {
    let bild: PHAsset
    let begriffe: [String]
    var id: String { bild.localIdentifier }
}

/// Die Arbeit an der Fotomediathek, bewusst außerhalb des Haupt-Threads.
enum FotoArbeit {
    private static let reihe = DispatchQueue(label: "de.basti.nova.bildtext", qos: .userInitiated)

    static func bildschirmfotos() -> [PHAsset] {
        let wahl = PHFetchOptions()
        wahl.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        wahl.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fund = PHAsset.fetchAssets(with: .image, options: wahl)
        return fund.objects(at: IndexSet(integersIn: 0..<fund.count))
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
    var lage = Lage.start
    var treffer: [FotoTreffer] = []
    var gewaehlt: Set<String> = []
    var geprueft = 0
    var gesamt = 0
    var unlesbar = 0
    var nurAuswahl = false                                   // iOS gibt nur ausgewählte Fotos frei
    var meldung: String?
    @ObservationIgnored private var lauf: Task<Void, Never>?

    func starte(_ begriffe: [String]) {
        lauf?.cancel()
        treffer = []; gewaehlt = []; geprueft = 0; gesamt = 0; unlesbar = 0; meldung = nil
        lage = .sucht
        lauf = Task { await suche(begriffe) }
    }

    func halte() {
        guard lage == .sucht else { return }
        lauf?.cancel()
        lage = .fertig
    }

    private func suche(_ begriffe: [String]) async {
        let recht = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard !Task.isCancelled else { return }
        guard recht == .authorized || recht == .limited else { lage = .abgelehnt; return }
        nurAuswahl = recht == .limited
        let bilder = FotoArbeit.bildschirmfotos()
        gesamt = bilder.count
        for bild in bilder {
            let text = await FotoArbeit.text(in: bild)
            guard !Task.isCancelled else { return }
            geprueft += 1
            guard let text else { unlesbar += 1; continue }
            let gefunden = begriffe.filter { text.localizedCaseInsensitiveContains($0) }
            if !gefunden.isEmpty {
                treffer.append(FotoTreffer(bild: bild, begriffe: gefunden))
                gewaehlt.insert(bild.localIdentifier)
            }
        }
        lage = .fertig
    }

    func loesche() async {
        let weg = treffer.filter { gewaehlt.contains($0.id) }
        guard !weg.isEmpty else { return }
        meldung = nil
        do {
            try await FotoArbeit.loesche(weg.map { $0.bild })
            let ids = Set(weg.map { $0.id })
            treffer.removeAll { ids.contains($0.id) }
            gewaehlt.subtract(ids)
            let wieviel = ids.count == 1 ? "1 Bild" : "\(ids.count) Bilder"
            meldung = "\(wieviel) gelöscht. Wiederherstellen geht in Fotos unter „Zuletzt gelöscht“ (30 Tage)."
        } catch {
            meldung = "Nichts gelöscht."
        }
    }
}

struct FotoAufraeumenAnsicht: View {
    @Environment(\.openURL) private var oeffne
    @AppStorage("fotoBegriffe") private var eingabe = "Terminus, Termius, Claude"
    @State private var suche = FotoSuche()
    @State private var gross: FotoTreffer?

    private var begriffe: [String] {
        eingabe.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Nova liest den Text in deinen Bildschirmfotos und zeigt dir die Treffer. Alles bleibt auf dem iPhone. Gelöscht wird erst, wenn du es bestätigst.")
                    .font(.subheadline).foregroundStyle(.secondary)
                TextField("Suchwörter, mit Komma getrennt", text: $eingabe)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(14).background(.white.opacity(0.08), in: .rect(cornerRadius: 14))
                    .disabled(suche.lage == .sucht)
                suchStand
                if !suche.treffer.isEmpty { raster }
            }
            .padding(16)
        }
        .navigationTitle("Fotos aufräumen")
        .safeAreaInset(edge: .bottom) {
            if suche.lage == .fertig && !suche.treffer.isEmpty { loeschKnopf }
        }
        .sheet(item: $gross) { t in grossAnsicht(t) }
        .onChange(of: suche.lage) { UIApplication.shared.isIdleTimerDisabled = suche.lage == .sucht }   // Bildschirm bleibt beim Suchen an
        .onDisappear { suche.halte(); UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var loeschKnopf: some View {
        Button(role: .destructive) { Task { await suche.loesche() } } label: {
            Label(suche.gewaehlt.count == 1 ? "1 Bild löschen" : "\(suche.gewaehlt.count) Bilder löschen", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent).tint(.red).controlSize(.large)
        .disabled(suche.gewaehlt.isEmpty)
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    @ViewBuilder private var suchStand: some View {
        if suche.lage == .sucht {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(suche.geprueft), total: Double(max(suche.gesamt, 1)))
                Text("\(suche.geprueft) von \(suche.gesamt) geprüft · \(suche.treffer.count) Treffer. Lass diese Seite offen.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Anhalten") { suche.halte() }.buttonStyle(.glass)
            }
        } else {
            Button { suche.starte(begriffe) } label: {
                Label("Bildschirmfotos durchsuchen", systemImage: "text.viewfinder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.large).tint(.blue)
            .disabled(begriffe.isEmpty)
        }
        if suche.lage == .abgelehnt {
            Text("Nova darf nicht auf deine Fotos zugreifen.").foregroundStyle(.orange)
            einstellungenKnopf
        }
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
        var t = suche.geprueft < suche.gesamt
            ? "Angehalten nach \(suche.geprueft) von \(suche.gesamt) Bildschirmfotos."
            : "\(suche.gesamt) Bildschirmfotos geprüft."
        if suche.unlesbar > 0 { t += " Nicht lesbar: \(suche.unlesbar)." }
        if suche.treffer.isEmpty { t += " Keine Treffer offen." }
        return t
    }

    private var raster: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(suche.gewaehlt.count) von \(suche.treffer.count) ausgewählt").font(.headline)
                Spacer()
                Button(suche.gewaehlt.count == suche.treffer.count ? "Keine" : "Alle") {
                    suche.gewaehlt = suche.gewaehlt.count == suche.treffer.count ? [] : Set(suche.treffer.map { $0.id })
                }
            }
            Text("Tippen wählt an oder ab. Die Lupe zeigt das Bild groß.").font(.footnote).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(suche.treffer) { t in kachel(t) }
            }
        }
    }

    private func kachel(_ t: FotoTreffer) -> some View {
        let an = suche.gewaehlt.contains(t.id)
        return VStack(spacing: 4) {
            Button { wechsle(t.id) } label: {
                FotoVorschau(bild: t.bild)
                    .aspectRatio(0.62, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .opacity(an ? 1 : 0.45)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: an ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(.white, an ? Color.blue : Color.black.opacity(0.4)).padding(6)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Treffer \(t.begriffe.joined(separator: ", "))")
            .accessibilityAddTraits(an ? .isSelected : [])
            .overlay(alignment: .bottomTrailing) {
                Button { gross = t } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).padding(4)
                    .accessibilityLabel("Groß ansehen")
            }
            Text(t.begriffe.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func grossAnsicht(_ t: FotoTreffer) -> some View {
        NavigationStack {
            FotoVorschau(bild: t.bild, gross: true)
                .padding(12)
                .navigationTitle(t.begriffe.joined(separator: ", "))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(suche.gewaehlt.contains(t.id) ? "Behalten" : "Zum Löschen") { wechsle(t.id); gross = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Fertig") { gross = nil } }
                }
        }
    }

    private func wechsle(_ id: String) {
        if suche.gewaehlt.contains(id) { suche.gewaehlt.remove(id) } else { suche.gewaehlt.insert(id) }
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
