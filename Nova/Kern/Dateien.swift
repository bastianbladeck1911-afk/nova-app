// Bastis Apple-Dateien für Nova: Ordner aus iCloud Drive, die er in den Einstellungen freigibt.
// Nova schickt Aufträge (auflisten, holen, ablegen, verschieben, löschen); die App erledigt sie still im Hintergrund.
// Zugriff nur innerhalb der freigegebenen Ordner – Pfade mit „..“ werden abgelehnt.
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct DateiFreigabe: Codable, Identifiable, Hashable {
    var name: String
    var lesezeichen: Data
    var id: String { name }
}

@MainActor
final class Dateien: ObservableObject {
    static let shared = Dateien()
    @Published private(set) var freigaben: [DateiFreigabe] = {
        guard let d = UserDefaults.standard.data(forKey: "dateiFreigaben") else { return [] }
        return (try? JSONDecoder().decode([DateiFreigabe].self, from: d)) ?? []
    }()

    private func sichern() {
        if let d = try? JSONEncoder().encode(freigaben) { UserDefaults.standard.set(d, forKey: "dateiFreigaben") }
    }

    /// Ordner aus der Dateiauswahl übernehmen (Lesezeichen bleibt über Neustarts gültig).
    func fuegeHinzu(_ url: URL) throws {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        let lz = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        var name = url.lastPathComponent
        if name == "Mobile Documents" || name.hasPrefix("com~apple~CloudDocs") { name = "iCloud Drive" }
        var n = name, i = 2
        while freigaben.contains(where: { $0.name == n }) { n = "\(name) \(i)"; i += 1 }
        freigaben.append(DateiFreigabe(name: n, lesezeichen: lz))
        sichern()
    }

    func entferne(_ f: DateiFreigabe) { freigaben.removeAll { $0 == f }; sichern() }

    // MARK: Aufträge ausführen

    struct Ergebnis { var ok: Bool; var meldung: String; var daten: [[String: Any]]? = nil }

    nonisolated static func ausfuehren(id: String, daten d: [String: String]) async -> Ergebnis {
        let freigaben = await MainActor.run { Dateien.shared.freigaben }
        let aktion = d["aktion"] ?? ""
        if aktion == "ordner" {
            return Ergebnis(ok: true, meldung: "\(freigaben.count) Ordner", daten: freigaben.map { ["pfad": $0.name, "ordner": true] })
        }
        guard !freigaben.isEmpty else { return Ergebnis(ok: false, meldung: "In der Nova-App ist noch kein Ordner freigegeben (Einstellungen › Dateien).") }
        do {
            let (wurzel, url, name) = try aufloesen(d["pfad"] ?? "", freigaben)
            let zugriff = wurzel.startAccessingSecurityScopedResource()
            defer { if zugriff { wurzel.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            switch aktion {
            case "liste":
                return Ergebnis(ok: true, meldung: "ok", daten: try auflisten(url, wurzel: wurzel, name: name, tief: d["tief"] == "1"))
            case "holen":
                let datei = try await herunterladen(url)
                let inhalt = try koordiniertLesen(datei)
                try await Dienst.shared.ladeHoch("/api/geraete-auftraege/\(id)/datei", inhalt)
                return Ergebnis(ok: true, meldung: "\(inhalt.count) Bytes")
            case "ablegen":
                let inhalt = try await Dienst.shared.holeRoh("/api/geraete-auftraege/\(id)/datei")
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try koordiniertSchreiben(inhalt, nach: url)
                return Ergebnis(ok: true, meldung: "abgelegt")
            case "neuer_ordner":
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                return Ergebnis(ok: true, meldung: "angelegt")
            case "verschieben":
                let (_, ziel, _) = try aufloesen(d["ziel"] ?? "", freigaben)
                try fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
                var fehler: NSError?, innen: Error?
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forMoving, writingItemAt: ziel, options: .forReplacing, error: &fehler) { a, b in
                    do { try fm.moveItem(at: a, to: b) } catch { innen = error }
                }
                if let f = fehler ?? innen { throw f }
                return Ergebnis(ok: true, meldung: "verschoben")
            case "loeschen":
                var fehler: NSError?, innen: Error?, papierkorb = false
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &fehler) { u in
                    do { try fm.trashItem(at: u, resultingItemURL: nil); papierkorb = true }
                    catch { do { try fm.removeItem(at: u) } catch { innen = error } }
                }
                if let f = fehler ?? innen { throw f }
                return Ergebnis(ok: true, meldung: papierkorb ? "In „Zuletzt gelöscht“ verschoben" : "Gelöscht")
            default:
                return Ergebnis(ok: false, meldung: "Unbekannte Dateiaktion")
            }
        } catch {
            return Ergebnis(ok: false, meldung: error.localizedDescription)
        }
    }

    enum DateiFehler: LocalizedError {
        case unbekannterOrdner(String), ungueltig, nichtGeladen
        var errorDescription: String? {
            switch self {
            case .unbekannterOrdner(let n): return "Kein freigegebener Ordner „\(n)“. Erst „nova-dateien ordner“ ansehen."
            case .ungueltig: return "Ungültiger Pfad."
            case .nichtGeladen: return "Die Datei liegt nur in iCloud und ließ sich nicht rechtzeitig laden."
            }
        }
    }

    /// „iCloud Drive/Rechnungen/x.pdf“ → (Ordner-URL, Datei-URL, Name der Freigabe)
    nonisolated private static func aufloesen(_ pfad: String, _ freigaben: [DateiFreigabe]) throws -> (URL, URL, String) {
        let teile = pfad.split(separator: "/").map(String.init)
        guard let erster = teile.first else { throw DateiFehler.ungueltig }
        guard !teile.contains(where: { $0 == ".." || $0 == "." }) else { throw DateiFehler.ungueltig }
        guard let f = freigaben.first(where: { $0.name == erster }) else { throw DateiFehler.unbekannterOrdner(erster) }
        var alt = false
        let wurzel = try URL(resolvingBookmarkData: f.lesezeichen, options: [], relativeTo: nil, bookmarkDataIsStale: &alt)
        var url = wurzel
        for t in teile.dropFirst() { url.appendPathComponent(t) }
        return (wurzel, url, f.name)
    }

    nonisolated private static func auflisten(_ url: URL, wurzel: URL, name: String, tief: Bool) throws -> [[String: Any]] {
        let fm = FileManager.default
        let schluessel: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        var urls: [URL] = []
        if tief, let e = fm.enumerator(at: url, includingPropertiesForKeys: schluessel) {
            for case let u as URL in e { urls.append(u); if urls.count >= 3000 { break } }
        } else {
            urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: schluessel)
        }
        let iso = ISO8601DateFormatter()
        let basis = wurzel.standardizedFileURL.path
        return urls.compactMap { (u: URL) -> [String: Any]? in
            var dateiname = u.lastPathComponent
            if dateiname.hasPrefix(".") && dateiname.hasSuffix(".icloud") {          // noch nicht geladene iCloud-Datei
                dateiname = String(dateiname.dropFirst().dropLast(7))
            } else if dateiname.hasPrefix(".") { return nil }
            let v = try? u.resourceValues(forKeys: Set(schluessel))
            let ordnerPfad = u.deletingLastPathComponent().standardizedFileURL.path
            let rel = ordnerPfad.hasPrefix(basis) ? String(ordnerPfad.dropFirst(basis.count)) : ""
            var e: [String: Any] = ["pfad": name + rel + "/" + dateiname, "ordner": v?.isDirectory ?? false]
            if let b = v?.fileSize { e["bytes"] = b }
            if let g = v?.contentModificationDate { e["geaendert"] = iso.string(from: g) }
            return e
        }
    }

    /// iCloud-Datei bei Bedarf erst auf das Gerät laden (bis 25 s – mehr Zeit gibt iOS im Hintergrund nicht).
    nonisolated private static func herunterladen(_ url: URL) async throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return url }
        let platzhalter = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
        guard fm.fileExists(atPath: platzhalter.path) else { throw CocoaError(.fileNoSuchFile) }
        try fm.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<50 {
            try await Task.sleep(nanoseconds: 500_000_000)
            if fm.fileExists(atPath: url.path) { return url }
        }
        throw DateiFehler.nichtGeladen
    }

    nonisolated private static func koordiniertLesen(_ url: URL) throws -> Data {
        var fehler: NSError?, inhalt: Data?, innen: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &fehler) { u in
            do { inhalt = try Data(contentsOf: u) } catch { innen = error }
        }
        if let f = fehler ?? innen { throw f }
        return inhalt ?? Data()
    }

    nonisolated private static func koordiniertSchreiben(_ inhalt: Data, nach url: URL) throws {
        var fehler: NSError?, innen: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &fehler) { u in
            do { try inhalt.write(to: u, options: .atomic) } catch { innen = error }
        }
        if let f = fehler ?? innen { throw f }
    }
}

/// Einstellungen › Dateien: Ordner aus iCloud Drive für Nova freigeben.
struct DateienAnsicht: View {
    @ObservedObject private var dateien = Dateien.shared
    @State private var auswahl = false
    @State private var fehler: String?

    var body: some View {
        List {
            Section {
                Text("Nova kann in diesen Ordnern Dateien suchen, öffnen, ablegen, verschieben und löschen – über dieses Gerät, im Hintergrund.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Freigegeben") {
                if dateien.freigaben.isEmpty {
                    Text("Noch nichts freigegeben").foregroundStyle(.secondary)
                }
                ForEach(dateien.freigaben) { f in
                    Label(f.name, systemImage: f.name == "iCloud Drive" ? "icloud.fill" : "folder.fill")
                }
                .onDelete { i in i.map { dateien.freigaben[$0] }.forEach(dateien.entferne) }
            }
            Section {
                Button { auswahl = true } label: { Label("Ordner freigeben", systemImage: "plus.circle.fill") }
            } footer: {
                Text("Tipp: In der Auswahl „iCloud Drive“ öffnen und oben rechts „Öffnen“ tippen – dann sieht Nova alles.")
            }
            if let f = fehler { Section { Text(f).foregroundStyle(.red) } }
        }
        .navigationTitle("Dateien")
        .fileImporter(isPresented: $auswahl, allowedContentTypes: [.folder]) { r in
            switch r {
            case .success(let url): do { try dateien.fuegeHinzu(url); fehler = nil } catch { fehler = error.localizedDescription }
            case .failure(let e): fehler = e.localizedDescription
            }
        }
    }
}
