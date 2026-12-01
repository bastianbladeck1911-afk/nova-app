// Einstellungen: genau wie in iOS – gruppierte Liste, farbige Kacheln, Unterseiten.
import SwiftUI

struct EinstellungenAnsicht: View {
    @Environment(NovaStand.self) private var stand
    @Environment(\.dismiss) private var zu
    @State private var alteAnsicht = false

    private var erlaubt: Int { stand.zugriffStand.values.filter { $0 == "ja" }.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ZugriffAnsicht() } label: {
                        zeile("hand.raised.fill", .blue, "Zugriff", stand.zugriffStand.isEmpty ? "" : "\(erlaubt) von \(Zugriff.alle.count)")
                    }
                    NavigationLink { WohnortAnsicht() } label: { zeile("house.fill", .orange, "Wohnort", stand.einstellungen?.ort ?? "") }
                    NavigationLink { DateienAnsicht() } label: { zeile("folder.fill", .blue, "Dateien", Dateien.shared.freigaben.isEmpty ? "" : "\(Dateien.shared.freigaben.count)") }
                    NavigationLink { FotoAufraeumenAnsicht() } label: { zeile("photo.on.rectangle", .pink, "Fotos aufräumen", "") }
                    NavigationLink { FotoSortierenAnsicht() } label: { zeile("square.grid.2x2.fill", .purple, "Fotos sortieren", "") }
                }
                Section {
                    Toggle(isOn: Binding(get: { stand.einstellungen?.anruf_bei_fragen ?? true }, set: { neu in
                        stand.einstellungen?.anruf_bei_fragen = neu
                        Task { struct E: Decodable { var ort: String? }; _ = try? await Dienst.shared.schicke("/api/einstellungen", ["anruf_bei_fragen": neu], als: E.self) }
                    })) { zeile("phone.fill", .green, "Bei Fragen anrufen", "") }
                } footer: { Text("Braucht Nova eine Entscheidung, klingelt dein iPhone. Sonst kommt nur eine Mitteilung mit Antwort-Knöpfen.") }
                Section {
                    NavigationLink { GeraeteAnsicht() } label: { zeile("iphone", .gray, "Geräte", "\(stand.einstellungen?.geraete?.count ?? 0)") }
                    NavigationLink { DiensteAnsicht() } label: {
                        let aus = (stand.einstellungen?.dienste ?? []).filter { !$0.laeuft }.count
                        zeile("server.rack", aus > 0 ? .orange : .green, "Dienste", aus > 0 ? "\(aus) aus" : "alle laufen")
                    }
                }
                Section {
                    NavigationLink { UeberAnsicht() } label: { zeile("info", .gray, "Über Nova", "") }
                    Button { alteAnsicht = true } label: { zeile("globe", .teal, "Alte Web-Ansicht", "") }
                        .foregroundStyle(.primary)
                }
            }
            .navigationTitle("Einstellungen")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
            .task { await stand.ladeEinstellungen() }
            .refreshable { await stand.ladeEinstellungen() }
            .fullScreenCover(isPresented: $alteAnsicht) {
                ZStack(alignment: .topTrailing) {
                    NovaWeb().ignoresSafeArea()
                    Button { alteAnsicht = false } label: { Image(systemName: "xmark") }
                        .buttonStyle(.glass).buttonBorderShape(.circle).padding(.trailing, 16).padding(.top, 4)
                }
            }
        }
    }

    private func zeile(_ s: String, _ f: Color, _ name: String, _ wert: String) -> some View {
        HStack(spacing: 14) {
            Kachel(symbol: s, farbe: f, groesse: 30)
            Text(name)
            Spacer()
            Text(wert).foregroundStyle(.secondary)
        }
    }
}

// MARK: Zugriff

struct ZugriffEintrag: Identifiable { let id: String; let name: String; let symbol: String; let farbe: Color }

let zugriffListe: [ZugriffEintrag] = [
    .init(id: "kalender", name: "Kalender", symbol: "calendar", farbe: .red),
    .init(id: "erinnerungen", name: "Erinnerungen", symbol: "checklist", farbe: .orange),
    .init(id: "kontakte", name: "Kontakte", symbol: "person.crop.circle.fill", farbe: .gray),
    .init(id: "fotos", name: "Fotos", symbol: "photo.on.rectangle", farbe: .pink),
    .init(id: "kamera", name: "Kamera", symbol: "camera.fill", farbe: .gray),
    .init(id: "mikrofon", name: "Mikrofon", symbol: "mic.fill", farbe: .orange),
    .init(id: "sprache", name: "Spracherkennung", symbol: "waveform", farbe: .purple),
    .init(id: "standort", name: "Standort", symbol: "location.fill", farbe: .blue),
    .init(id: "standortImmer", name: "Standort (immer)", symbol: "location.circle.fill", farbe: .blue),
    .init(id: "genauerOrt", name: "Genauer Standort", symbol: "scope", farbe: .blue),
    .init(id: "mitteilungen", name: "Mitteilungen", symbol: "bell.badge.fill", farbe: .red),
    .init(id: "zeitkritisch", name: "Zeitkritische Mitteilungen", symbol: "clock.badge.exclamationmark.fill", farbe: .red),
    .init(id: "kritisch", name: "Kritische Hinweise", symbol: "exclamationmark.triangle.fill", farbe: .red),
    .init(id: "fokus", name: "Fokus-Status", symbol: "moon.fill", farbe: .indigo),
    .init(id: "bewegung", name: "Bewegung & Fitness", symbol: "figure.walk", farbe: .green),
    .init(id: "gesundheit", name: "Health", symbol: "heart.fill", farbe: .pink),
    .init(id: "home", name: "Home", symbol: "house.fill", farbe: .orange),
    .init(id: "siri", name: "Siri", symbol: "waveform.circle.fill", farbe: .purple),
    .init(id: "faceid", name: "Face ID", symbol: "faceid", farbe: .green),
    .init(id: "bluetooth", name: "Bluetooth", symbol: "dot.radiowaves.left.and.right", farbe: .blue),
    .init(id: "lokalesNetz", name: "Lokales Netzwerk", symbol: "network", farbe: .blue),
    .init(id: "wlan", name: "WLAN-Name", symbol: "wifi", farbe: .blue),
    .init(id: "nfc", name: "NFC", symbol: "wave.3.right", farbe: .gray),
    .init(id: "naehe", name: "Ultrabreitband (Nähe)", symbol: "dot.circle.viewfinder", farbe: .teal),
    .init(id: "musik", name: "Musik", symbol: "music.note", farbe: .red),
    .init(id: "tracking", name: "Tracking", symbol: "hand.raised.fill", farbe: .blue),
    .init(id: "hintergrund", name: "Hintergrundaktualisierung", symbol: "arrow.clockwise", farbe: .gray),
    .init(id: "zwischenablage", name: "Zwischenablage", symbol: "doc.on.clipboard", farbe: .gray),
    .init(id: "bildschirmzeit", name: "Bildschirmzeit", symbol: "hourglass", farbe: .indigo),
    .init(id: "geraetinfo", name: "Geräteinfos (Akku, Speicher)", symbol: "iphone", farbe: .green),
    .init(id: "haptik", name: "Vibration", symbol: "iphone.radiowaves.left.and.right", farbe: .orange),
]

struct ZugriffAnsicht: View {
    @Environment(NovaStand.self) private var stand
    @Environment(\.openURL) private var oeffne
    @State private var tests: [String: (Bool, String)] = [:]
    @State private var laeuft: Set<String> = []
    @State private var fragtAlle = false

    private static let worte = ["jedesmal": "Fragt jedes Mal", "ja": "Erlaubt", "teilweise": "Teilweise", "nein": "Abgelehnt", "offen": "Nicht gefragt",
                                "gefragt": "Gefragt", "fehlt": "Fehlt in der App", "nicht da": "Nicht vorhanden"]

    var body: some View {
        List {
            Section {
                Button { Task { await alleErlauben() } } label: { Label(fragtAlle ? "Frage nach …" : "Alle erlauben", systemImage: "checkmark.shield") }
                    .disabled(fragtAlle)
                Button { Task { for z in zugriffListe { await teste(z.id) } } } label: { Label("Alle testen", systemImage: "play.circle") }
            } footer: { Text("iOS fragt bei jeder Berechtigung einmal nach. Tippe eine Zeile an, um sie mit einem echten Test zu prüfen.") }

            Section {
                ForEach(zugriffListe) { z in
                    Button { Task { await teste(z.id) } } label: {
                        HStack(spacing: 14) {
                            Kachel(symbol: z.symbol, farbe: z.farbe, groesse: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(z.name).foregroundStyle(.primary)
                                if let t = tests[z.id] { Text(t.1).font(.footnote).foregroundStyle(t.0 ? .green : .orange) }
                            }
                            Spacer()
                            if laeuft.contains(z.id) { ProgressView() }
                            else {
                                let w = stand.zugriffStand[z.id] ?? ""
                                Text(Self.worte[w] ?? w).foregroundStyle(w == "ja" ? Color.green : .secondary).font(.subheadline)
                            }
                        }
                    }
                }
            }
            Section {
                Button { if let u = URL(string: UIApplication.openSettingsURLString) { oeffne(u) } } label: { Label("In den iOS-Einstellungen ändern", systemImage: "gear") }
            }
        }
        .navigationTitle("Zugriff")
        .task { stand.zugriffStand = await Zugriff.shared.standAlle() }
    }

    private func alleErlauben() async {
        fragtAlle = true
        for z in Zugriff.alle { await Zugriff.shared.frage(z) }
        stand.zugriffStand = await Zugriff.shared.standAlle()
        fragtAlle = false
        await Zugriff.shared.melde()
    }

    private func teste(_ k: String) async {
        laeuft.insert(k)
        let r = await Zugriff.shared.teste(k)
        withAnimation { tests[k] = r; laeuft.remove(k) }
        stand.zugriffStand = await Zugriff.shared.standAlle()
    }
}

// MARK: Weitere Unterseiten

struct WohnortAnsicht: View {
    @Environment(NovaStand.self) private var stand
    @State private var ort = ""
    @State private var meldung: String?

    var body: some View {
        Form {
            Section {
                TextField("Ort oder Postleitzahl", text: $ort).submitLabel(.done).onSubmit { Task { await sichere() } }
            } footer: {
                Text(meldung ?? "Fürs Wetter nimmt Nova deinen aktuellen Standort. Der Wohnort gilt, wenn der Standort fehlt.")
            }
            Section { Button("Sichern") { Task { await sichere() } }.disabled(ort.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
        .navigationTitle("Wohnort")
        .onAppear { ort = stand.einstellungen?.ort ?? "" }
    }

    private func sichere() async {
        struct E: Decodable { var ort: String?; var region: String? }
        do {
            let e = try await Dienst.shared.schicke("/api/einstellungen", ["ort": ort], als: E.self)
            meldung = "Gesichert: \(e.ort ?? ort)\(e.region.map { ", " + $0 } ?? "")."
            await stand.ladeEinstellungen(); await stand.aktualisiere()
        } catch { meldung = error.localizedDescription }
    }
}

struct GeraeteAnsicht: View {
    @Environment(NovaStand.self) private var stand
    var body: some View {
        List {
            Section {
                ForEach(stand.einstellungen?.geraete ?? [], id: \.self) { g in
                    Label(g, systemImage: g.lowercased().contains("ipad") ? "ipad" : "iphone")
                }
            } footer: { Text("Nur diese Geräte dürfen Nova öffnen. Neue Geräte gibt Claude frei.") }
        }
        .navigationTitle("Geräte")
    }
}

struct DiensteAnsicht: View {
    @Environment(NovaStand.self) private var stand
    var body: some View {
        List {
            ForEach(stand.einstellungen?.dienste ?? []) { d in
                HStack {
                    Circle().fill(d.laeuft ? Color.green : .orange).frame(width: 9, height: 9)
                    Text(d.name)
                    Spacer()
                    Text(d.laeuft ? "läuft" : "aus").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Dienste")
        .refreshable { await stand.ladeEinstellungen() }
    }
}

struct UeberAnsicht: View {
    @Environment(NovaStand.self) private var stand
    private var info: (String, String) {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }
    var body: some View {
        List {
            Section {
                LabeledContent("App", value: "\(info.0) (Build \(info.1))")
                LabeledContent("Server", value: stand.einstellungen?.fassung ?? "–")
                LabeledContent("Läuft auf", value: "Nova-Server")
            }
            Section { Text("Nova ist dein persönlicher Butler. Gebaut mit Claude.").foregroundStyle(.secondary) }
        }
        .navigationTitle("Über Nova")
    }
}
