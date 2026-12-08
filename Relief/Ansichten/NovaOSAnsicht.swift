import SwiftUI

/// Nova OS: Not-Aus, Freigaben (Okay per Face ID), Tresor und Geräte – alles am neuen Hub.
struct NovaOSAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @State private var notaus: NovaOS.NotausStand? = nil
    @State private var anfragen: [NovaOS.Anfrage] = []
    @State private var stand: NovaOS.Stand? = nil
    @State private var zugaenge: [NovaOS.Zugang] = []
    @State private var erreichbar: Bool? = nil
    @State private var meldung: (Bool, String)? = nil
    @State private var arbeitet = false
    @State private var pruefen: (NovaOS.Anfrage, NovaOS.Vorlage)? = nil
    @State private var eingabe: Eingabe? = nil
    @State private var kandidat: NovaOS.Kandidat? = nil
    @State private var fingerabdruck: String? = nil
    @State private var notausFrage = false

    struct Eingabe: Identifiable { let name: String; let ersetzen: Bool; var id: String { name } }

    /// Angemeldet heißt: Name UND Fingerabdruck passen (nach Face-ID-Änderung ist der alte Schlüssel unbrauchbar).
    private var angemeldet: Bool {
        guard let fp = NovaOS.eigenerFingerabdruck else { return false }
        return stand?.geraete.contains { $0.name == NovaOS.geraet && !$0.gesperrt && $0.fingerabdruck == fp } ?? false
    }
    private var schluesselPasstNicht: Bool {
        !angemeldet && (stand?.geraete.contains { $0.name == NovaOS.geraet } ?? false)
    }

    var body: some View {
        NavigationStack {
            List {
                if let meldung {
                    Section { Label(meldung.1, systemImage: meldung.0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(meldung.0 ? Color.green : Color.red) }
                }
                if erreichbar == false {
                    Section { Text("Nova OS ist noch nicht erreichbar. Das ist normal, bis der Mini-PC neu eingerichtet ist.")
                        .foregroundStyle(Color.secondary) }
                }
                startBereich
                notausBereich
                if angemeldet { freigabenBereich; tresorBereich }
                geraeteBereich
            }
            .disabled(arbeitet)
            .navigationTitle("Nova OS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
            .refreshable { await lade() }
            .task { while !Task.isCancelled { await lade(); try? await Task.sleep(for: .seconds(5)) } }
            .sheet(isPresented: Binding(get: { pruefen != nil }, set: { if !$0 { pruefen = nil } })) {
                if let p = pruefen { FreigabeBlatt(anfrage: p.0, vorlage: p.1) { ja in pruefen = nil; entscheiden(p.0, p.1, ja) } }
            }
            .sheet(item: $eingabe) { e in TresorBlatt(name: e.name, ersetzen: e.ersetzen) { name, wert in eingabe = nil; eintragen(name, wert, e.ersetzen) } }
            .confirmationDialog("Alle KIs sofort stoppen?", isPresented: $notausFrage, titleVisibility: .visible) {
                Button("Not-Aus auslösen", role: .destructive) {
                    los(nil) {
                        let f = try await NovaOS.notausAusloesen()
                        meldung = f.isEmpty ? (true, "Not-Aus ist aktiv, alle KIs gestoppt") : (false, "Not-Aus aktiv, aber: " + f.joined(separator: "; "))
                    }
                }
            }
        }
    }

    // MARK: Bereiche
    /// „Nova starten“: legt einen Startwunsch in den Dateien-Ordner der App. Der Mini-PC liest ihn nur per USB-Kabel
    /// (das Kabel beweist, dass das iPhone wirklich dort liegt) und startet dann Animation und Einrichtung.
    private var startBereich: some View {
        Section {
            Button {
                do {
                    let ordner = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                        .appendingPathComponent("Start", isDirectory: true)
                    try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
                    let inhalt = try JSONSerialization.data(withJSONObject: ["zeit": Date().timeIntervalSince1970])
                    try inhalt.write(to: ordner.appendingPathComponent("nova-start.json"), options: .atomic)
                    meldung = (true, "Jetzt das iPhone per Kabel an den Mini-PC stecken und entsperren (15 Minuten Zeit).")
                } catch {
                    meldung = (false, "Startwunsch ging nicht: \(error.localizedDescription)")
                }
            } label: {
                Label("Nova starten", systemImage: "power.circle.fill").font(.title3.bold()).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.blue)
        } footer: { Text("Beim ersten Mal startet danach die Einrichtung am Bildschirm des Mini-PCs.") }
    }

    private var notausBereich: some View {
        Section {
            if notaus?.aktiv == true {
                Label("Not-Aus ist aktiv – alle KIs stehen.", systemImage: "stop.circle.fill").foregroundStyle(Color.red).font(.headline)
                Button("Not-Aus aufheben (Face ID)") { los("Not-Aus aufgehoben") { try await NovaOS.notausAufheben() } }
                    .disabled(!angemeldet)
            } else {
                Button { notausFrage = true } label: {
                    Label("Not-Aus", systemImage: "stop.circle.fill").font(.title3.bold()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(notaus == nil || !NovaOS.schluessel.vorhanden)
            }
        } footer: { Text("Stoppt sofort alle KIs. Aufheben geht nur mit Face ID.") }
    }

    private var freigabenBereich: some View {
        Section("Freigaben") {
            if anfragen.isEmpty { Text("Nichts wartet auf dich.").foregroundStyle(Color.secondary) }
            ForEach(anfragen) { a in
                VStack(alignment: .leading, spacing: 6) {
                    Text(NovaOS.sauber(a.text)).font(.body.weight(.semibold))
                    Text("\(a.akteur) · noch \(max(0, a.noch_sekunden) / 60) Min.").font(.caption).foregroundStyle(Color.secondary)
                    HStack {
                        Button("Ansehen") { ansehen(a) }.buttonStyle(.borderedProminent)
                        Button("Ablehnen", role: .destructive) { los("Abgelehnt") { try await NovaOS.ablehnen(a.id) } }.buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var tresorBereich: some View {
        Section {
            let namen = Set(zugaenge.map(\.name))
            ForEach(NovaOS.pflicht.filter { !namen.contains($0) }, id: \.self) { n in
                Button { eingabe = Eingabe(name: n, ersetzen: false) } label: { Label("Fehlt noch: \(n)", systemImage: "plus.circle") }
            }
            ForEach(zugaenge) { z in
                Label(z.name, systemImage: "key.fill")
                    .swipeActions {
                        Button("Löschen", role: .destructive) { los("„\(z.name)“ gelöscht") { _ = try await NovaOS.tresorAendern(aktion: "loeschen", name: z.name, wert: nil) } }
                        Button("Ersetzen") { eingabe = Eingabe(name: z.name, ersetzen: true) }
                    }
            }
            Button { eingabe = Eingabe(name: "", ersetzen: false) } label: { Label("Anderen Zugang eintragen", systemImage: "plus") }
        } header: { Text("Tresor") } footer: { Text("Verschlüsselt auf dem Mini-PC. Keine KI sieht die Werte. Zum Ändern nach links wischen.") }
    }

    private var geraeteBereich: some View {
        Section {
            ForEach(stand?.geraete ?? []) { g in
                LabeledContent {
                    Text(g.gesperrt ? "gesperrt" : g.fingerabdruck).font(.caption.monospaced())
                } label: {
                    Label(g.name + (g.name == NovaOS.geraet ? " (dieses)" : ""), systemImage: g.gesperrt ? "lock.fill" : "checkmark.seal.fill")
                }
            }
            ForEach(stand?.ausstehend ?? []) { a in
                Label("\(a.geraet): aktiv in \(a.in_sekunden / 3600 + 1) Std.", systemImage: "hourglass")
            }
            if angemeldet, let s = stand, NovaOS.festerHub != s.hub {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nova hat eine neue Kennung (z. B. nach einem Notfall mit dem Papiercode). Nur übernehmen, wenn du das selbst gemacht hast.")
                        .foregroundStyle(Color.orange)
                    Button("Neue Kennung übernehmen") { NovaOS.festerHub = s.hub }
                }
            }
            if schluesselPasstNicht {
                Text("Der Schlüssel in diesem Gerät passt nicht mehr (z. B. Face ID neu eingerichtet). Das Gerät muss am Mini-PC neu eingetragen werden.")
                    .foregroundStyle(Color.orange)
            }
            if !angemeldet && !schluesselPasstNicht && erreichbar == true {
                Button("Mit Nova verbinden") {
                    los(nil) { fingerabdruck = try await NovaOS.anmelden() }
                }
                if let fingerabdruck {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fingerabdruck").font(.caption).foregroundStyle(Color.secondary)
                        Text(fingerabdruck).font(.title3.monospaced())
                        Text("Muss am Mini-PC genauso aussehen.").font(.caption)
                    }
                }
            }
            if angemeldet {
                Button("Neues Gerät bestätigen") { los(nil) { kandidat = try await NovaOS.kandidat() } }
                if let k = kandidat {
                    if let g = k.geraet, let o = k.oeffentlich, let fp = NovaOS.fingerabdruck(base64: o),
                       stand?.geraete.contains(where: { $0.name == g }) == false, stand?.ausstehend.contains(where: { $0.geraet == g }) == false {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Neues Gerät: \(g)").font(.headline)
                            Text(fp).font(.title3.monospaced())
                            if let a = k.absender, !a.isEmpty { Text("Angemeldet von: \(a)").font(.caption).foregroundStyle(Color.secondary) }
                            Text("Muss auf dem neuen Gerät genauso aussehen. Aktiv nach 72 Stunden.").font(.caption)
                            Button("Bestätigen (Face ID)") {
                                los("Bestätigt") { _ = try await NovaOS.bestaetigen(k); kandidat = nil }
                            }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        Text("Kein neues Gerät gefunden. Erst auf dem neuen Gerät „Mit Nova verbinden“ tippen.").foregroundStyle(Color.secondary)
                    }
                }
            }
        } header: { Text("Geräte") } footer: {
            if !angemeldet { Text("Verbinden geht nur, wenn die Einrichtung am Mini-PC es gerade erlaubt.") }
        }
    }

    // MARK: Abläufe
    private func lade() async {
        notaus = try? await NovaOS.notausStand()          // unabhängig vom Hub: der Not-Aus muss auch gehen, wenn der Hub hängt
        do {
            let s = try await NovaOS.stand()
            stand = s; erreichbar = true
            if NovaOS.festerHub == nil && angemeldet { NovaOS.festerHub = s.hub }   // App neu installiert, Gerät bekannt
        } catch { erreichbar = notaus != nil ? true : false; return }
        if angemeldet {
            anfragen = (try? await NovaOS.anfragen().anfragen) ?? []
            zugaenge = (try? await NovaOS.tresor()) ?? zugaenge
        }
    }

    private func ansehen(_ a: NovaOS.Anfrage) {
        los(nil) { pruefen = (a, try await NovaOS.okayVorlage(a.id)) }
    }

    private func entscheiden(_ a: NovaOS.Anfrage, _ v: NovaOS.Vorlage, _ ja: Bool) {
        if ja {
            los(nil) {
                let s = try await NovaOS.okay(a.id, v)
                meldung = (s == "ausgefuehrt", s == "ausgefuehrt" ? "Freigegeben und erledigt" : "Freigegeben, aber: \(s)")
            }
        } else {
            los("Abgelehnt") { try await NovaOS.ablehnen(a.id) }
        }
    }

    private func eintragen(_ name: String, _ wert: String, _ ersetzen: Bool) {
        if !ersetzen && zugaenge.contains(where: { $0.name == name }) {
            meldung = (false, "„\(name)“ gibt es schon – zum Ersetzen in der Liste nach links wischen"); return
        }
        los("„\(name)“ liegt im Tresor") { _ = try await NovaOS.tresorAendern(aktion: ersetzen ? "ersetzen" : "eintragen", name: name, wert: wert) }
    }

    private func los(_ erfolg: String?, _ schritt: @escaping () async throws -> Void) {
        arbeitet = true
        Task {
            do { try await schritt(); if let erfolg { meldung = (true, erfolg) } }
            catch { meldung = (false, error.localizedDescription) }
            await lade(); arbeitet = false
        }
    }
}

/// Zeigt genau, was freigegeben wird – aus dem Inhalt, der unterschrieben wird.
private struct FreigabeBlatt: View {
    let anfrage: NovaOS.Anfrage
    let vorlage: NovaOS.Vorlage
    let fertig: (Bool) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(NovaOS.sauber(vorlage.text ?? anfrage.text)).font(.title3.weight(.semibold))
                    LabeledContent("Zweck") { Text(NovaOS.sauber(vorlage.zweck)).font(.callout.monospaced()) }
                }
                Section("Genau das wird unterschrieben") {
                    let z = Self.zeilen(vorlage.inhalt)
                    ForEach(z.indices, id: \.self) { i in
                        LabeledContent(z[i].0) {
                            Text(z[i].1).font(.callout.monospaced()).multilineTextAlignment(.trailing).textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("Freigabe").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Ablehnen", role: .destructive) { fertig(false) }.buttonStyle(.bordered)
                    Button("Okay (Face ID)") { fertig(true) }.buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
    }

    /// Felder des signierten Inhalts; „handlung“ wird aufgeklappt, die interne Kennung weggelassen.
    static func zeilen(_ inhalt: JWert) -> [(String, String)] {
        guard case .objekt(let o) = inhalt else { return [("inhalt", inhalt.kanonisch)] }
        var r: [(String, String)] = []
        for k in o.keys.sorted() where k != "id" {
            if k == "handlung", case .objekt(let h)? = o[k] {
                for hk in h.keys.sorted() { r.append(("handlung." + hk, text(h[hk] ?? .nichts))) }
            } else { r.append((k, text(o[k] ?? .nichts))) }
        }
        return r
    }

    static func text(_ w: JWert) -> String {
        if case .text(let t) = w { return NovaOS.sauber(t) }
        return NovaOS.sauber(w.kanonisch)
    }
}

/// Zugang eintragen: Name und Wert. Der Wert wird nicht angezeigt und nur an den Hub geschickt.
private struct TresorBlatt: View {
    @State var name: String
    let ersetzen: Bool
    let fertig: (String, String) -> Void
    private let fest: Bool

    init(name: String, ersetzen: Bool, fertig: @escaping (String, String) -> Void) {
        _name = State(initialValue: name); self.ersetzen = ersetzen; self.fertig = fertig
        fest = ersetzen || NovaOS.pflicht.contains(name)
    }
    @State private var wert = ""
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("z. B. ha-token", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(fest)
                }
                Section { SecureField("Wert einfügen", text: $wert) } header: { Text("Wert") } footer: {
                    Text("Nach dem Speichern fragt Face ID. Der Wert ist danach nur noch im Tresor.")
                }
            }
            .navigationTitle(ersetzen ? "Zugang ersetzen" : "Zugang eintragen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { schliessen() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { fertig(name.trimmingCharacters(in: .whitespaces), wert) }
                        .disabled(wert.isEmpty || !NovaOS.nameOk(name))
                }
            }
        }
    }
}
