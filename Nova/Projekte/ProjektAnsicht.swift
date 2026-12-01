// Ein Projekt: Chat (Antworten erscheinen Wort für Wort), Meldungen der Routinen, Routinen und der Schmierzettel.
import SwiftUI

enum Reiter: String, CaseIterable, Identifiable {
    case chat = "Chat", meldungen = "Meldungen", routinen = "Routinen", notizen = "Notizen"
    var id: String { rawValue }
}

struct ProjektAnsicht: View {
    let projekt: Projekt
    @Environment(NovaStand.self) private var stand
    @State private var reiter: Reiter = .chat
    @State private var detail: ProjektDetail?
    @State private var wolke: [String: WolkeStand] = [:]
    @State private var fehler: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Bereich", selection: $reiter) {
                ForEach(Reiter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)

            // Links und rechts wischen blättert zwischen den Bereichen (wie Seiten in iOS)
            TabView(selection: $reiter.animation(.smooth)) {
                ChatAnsicht(projekt: projekt, verlauf: detail?.verlauf ?? [], neu: lade).tag(Reiter.chat)
                MeldungenAnsicht(verlauf: detail?.verlauf ?? [], routinen: detail?.routinen ?? [], wolke: wolke)
                    .refreshable { await lade() }.tag(Reiter.meldungen)
                RoutinenAnsicht(routinen: detail?.routinen ?? [], wolke: wolke)
                    .refreshable { await lade() }.tag(Reiter.routinen)
                NotizenAnsicht(projekt: projekt, text: detail?.notizen ?? "").tag(Reiter.notizen)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)
        }
        .background { ProjektGrund() }
        .navigationTitle(projekt.name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: reiter)
        .task { await lade(); await stand.gelesen(projekt.id) }
        .onReceive(NotificationCenter.default.publisher(for: .novaSync)) { _ in Task { await lade() } }
        .overlay(alignment: .top) {
            if let f = fehler { Text(f).font(.footnote).padding(10).glassEffect(.regular.tint(.red.opacity(0.3)), in: .capsule).padding(.top, 56) }
        }
        .onAppear {
            let a = ProcessInfo.processInfo.arguments
            if Zeit.demo, let i = a.firstIndex(of: "-Reiter"), i + 1 < a.count, let r = Reiter(rawValue: a[i + 1]) { reiter = r }
        }
    }

    private func lade() async {
        do {
            let d = try await Dienst.shared.hole("/api/projekte/\(projekt.id)", als: ProjektDetail.self)
            withAnimation(.smooth) { detail = d; fehler = nil }
            if d.routinen.contains(where: { $0.wolke != nil }) {
                struct W: Decodable { var wolke: [String: WolkeStand] }
                if let w = try? await Dienst.shared.hole("/api/projekte/\(projekt.id)/wolke", als: W.self) { wolke = w.wolke }
            }
        } catch {
            fehler = error.localizedDescription
        }
    }
}

// MARK: Chat

struct ChatAnsicht: View {
    let projekt: Projekt
    @Environment(NovaStand.self) private var stand
    let verlauf: [Eintrag]
    var neu: () async -> Void
    @State private var eigene: [Eintrag] = []
    @State private var text = ""
    @State private var antwortet = false
    @State private var gesendet = 0
    @State private var hoert = false
    @State private var zieht = false
    @State private var gezogen = 0
    @FocusState private var tippt: Bool

    private func diktatAn() {
        hoert = true; tippt = false
        Zugriff.shared.diktatZiel = { d in
            if let t = d["text"] as? String { text = t }
            if d["fehler"] != nil || d["fertig"] as? Bool == true { diktatAus() }
        }
        Task { await Zugriff.shared.diktatStart() }
    }

    private func diktatAus() {
        guard hoert else { return }
        hoert = false
        Zugriff.shared.diktatZiel = nil
        Zugriff.shared.diktatStopp()
    }

    private var alle: [Eintrag] {
        let basis = verlauf.filter { $0.wer != "routine" }
        return basis + eigene.filter { e in !basis.contains { $0.wer == e.wer && $0.text == e.text } }
    }

    var body: some View {
        ScrollViewReader { leser in
            ScrollView {
                LazyVStack(spacing: 18) {
                    if alle.isEmpty {
                        ContentUnavailableView("Schreib Nova", systemImage: "bubble.left.and.text.bubble.right",
                                               description: Text("Frag etwas zu \(projekt.name) oder gib einen Auftrag."))
                            .padding(.top, 40)
                    }
                    ForEach(Array(alle.enumerated()), id: \.offset) { i, e in
                        Blase(eintrag: e, zeigeZeit: zeigeZeit(i), zeigeName: i == 0 || alle[i - 1].wer != e.wer || zeigeZeit(i),
                              antworten: i == alle.count - 1 && !antwortet ? { wahl in text = wahl; Task { await sende() } } : nil)
                            .id(i)
                    }
                    if antwortet && (alle.last?.wer != "nova" || alle.last?.text.isEmpty == true) {
                        HStack { DenktPunkte(); Spacer() }.padding(.leading, 4).id("denkt")
                    }
                    // Nova arbeitet gerade an einem Auftrag dieses Projekts (z. B. von der Uhr): aktuellen Schritt zeigen
                    if let a = stand.auftraege.first(where: { $0.pid == projekt.id && $0.status == "laeuft" }) {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(.white)
                            Text(a.stand?.isEmpty == false ? a.stand! : "Nova arbeitet …").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                                .contentTransition(.opacity).animation(.smooth, value: a.stand)
                            Spacer()
                        }
                        .padding(.leading, 2).id("arbeitet")
                    }
                }
                .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .refreshable { await neu() }
            // Am Ende weiter nach oben ziehen = Chat aktualisieren (wie Herunterziehen, nur dort, wo neue Nachrichten kommen)
            .onScrollGeometryChange(for: CGFloat.self) { g in
                g.contentOffset.y + g.containerSize.height - g.contentSize.height - g.contentInsets.bottom
            } action: { _, ueber in
                if ueber > 70 && !zieht {
                    zieht = true; gezogen += 1
                    Task { await neu(); try? await Task.sleep(nanoseconds: 400_000_000); zieht = false }
                }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: gezogen)
            .overlay(alignment: .bottom) {
                if zieht { ProgressView().tint(.white).padding(10).glassEffect(.regular, in: .circle).padding(.bottom, 8).transition(.opacity) }
            }
            .animation(.smooth, value: zieht)
            .onChange(of: alle.count) { withAnimation(.smooth) { leser.scrollTo(alle.count - 1, anchor: .bottom) } }
            .onChange(of: stand.auftraege.first(where: { $0.pid == projekt.id && $0.status == "laeuft" })?.id) { alt, jetzt in
                if alt != nil && jetzt == nil { Task { await neu() } }          // Nova ist fertig: Antwort holen
            }
            .onChange(of: alle.last?.text) { leser.scrollTo(alle.count - 1, anchor: .bottom) }
        }
        .safeAreaInset(edge: .bottom) { eingabe }
        .sensoryFeedback(.impact(weight: .light), trigger: gesendet)
    }

    /// Zeitstempel nur über der ersten Nachricht und nach mehr als 15 Minuten Pause.
    private func zeigeZeit(_ i: Int) -> Bool {
        guard i > 0, let vorher = Zeit.lies(alle[i - 1].zeit), let jetzt = Zeit.lies(alle[i].zeit) else { return true }
        return jetzt.timeIntervalSince(vorher) > 900
    }

    private var eingabe: some View {
        let leer = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 6) {
            TextField("Nachricht an Nova", text: $text, axis: .vertical)
                .lineLimit(1...6).focused($tippt)
                .padding(.leading, 16).padding(.vertical, 10)
            if leer && !antwortet {                         // leer: Mikrofon (sprechen statt tippen), wie in iMessage
                Button { hoert ? diktatAus() : diktatAn() } label: {
                    Image(systemName: hoert ? "waveform" : "mic.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .symbolEffect(.variableColor.iterative, isActive: hoert)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(hoert ? Color.red : Color.white.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6).padding(.bottom, 5)
                .accessibilityLabel(hoert ? "Zuhören beenden" : "Sprechen")
                .transition(.scale.combined(with: .opacity))
            } else {
                Button { if hoert { diktatAus() }; Task { await sende() } } label: {
                    Image(systemName: antwortet ? "ellipsis" : "arrow.up")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(leer || antwortet ? Color.white.opacity(0.15) : Color.blue))
                }
                .buttonStyle(.plain)
                .disabled(antwortet || leer)
                .padding(.trailing, 6).padding(.bottom, 5)
                .accessibilityLabel("Senden")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.2), value: leer)
        .glassEffect(.regular, in: .rect(cornerRadius: 21))
        .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 4)
        // Text, der darunter durchläuft, blendet sanft aus statt mit dem Eingabefeld zu überlappen
        .background {                                   // Text darunter blendet weich aus, statt mit dem Feld zu überlappen
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
                .padding(.top, -28).ignoresSafeArea(edges: .bottom)
        }
    }

    private func sende() async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !antwortet else { return }
        text = ""; gesendet += 1; antwortet = true
        let jetzt = Zeit.iso(Date())
        withAnimation(.smooth) {
            eigene.append(Eintrag(zeit: jetzt, wer: "du", text: t))
            eigene.append(Eintrag(zeit: jetzt, wer: "nova", text: ""))
        }
        do {
            for try await s in Dienst.shared.strom("/api/projekte/\(projekt.id)/nachricht", ["text": t]) {
                if case .teil(let w) = s, let i = eigene.indices.last { eigene[i].text += w }
            }
        } catch {
            if let i = eigene.indices.last, eigene[i].text.isEmpty { eigene[i].text = error.localizedDescription }
        }
        antwortet = false
        await neu()
        eigene.removeAll()
    }
}

struct Blase: View {
    let eintrag: Eintrag
    var zeigeZeit = false
    var zeigeName = true
    /// Nur bei der letzten Nachricht: Antworten auf Novas Rückfrage als Knöpfe
    var antworten: ((String) -> Void)? = nil
    private var meine: Bool { eintrag.wer == "du" }
    /// „[per Uhr] …“ als Symbol statt Text
    private var quelle: (symbol: String, text: String, name: String)? {
        for (marke, symbol, name) in [("[per Uhr] ", "applewatch", "per Uhr"), ("[per Siri] ", "waveform", "per Siri"), ("[per Sprache] ", "mic.fill", "gesprochen")]
            where eintrag.text.hasPrefix(marke) {
            return (symbol, String(eintrag.text.dropFirst(marke.count)), name)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: meine ? .trailing : .leading, spacing: 6) {
            if zeigeZeit, let d = Zeit.lies(eintrag.zeit) {
                Text(Zeit.tagUhr(d)).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity).padding(.bottom, 2)
            }
            if meine {
                HStack {
                    Spacer(minLength: 60)
                    VStack(alignment: .trailing, spacing: 4) {
                        if let q = quelle {
                            Label(q.name, systemImage: q.symbol).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                                .labelStyle(.titleAndIcon)
                        }
                        Text(quelle?.text ?? eintrag.text)
                            .font(.body)
                            .contextMenu { Button { UIPasteboard.general.string = quelle?.text ?? eintrag.text } label: { Label("Kopieren", systemImage: "doc.on.doc") } }
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(red: 0.04, green: 0.47, blue: 1)))
                            .textSelection(.enabled)
                    }
                }
            } else if eintrag.text.isEmpty {
                DenktPunkte()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if zeigeName {
                        Label("Nova", systemImage: "sparkle").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                    }
                    AntwortText(text: eintrag.text)
                        .contextMenu { Button { UIPasteboard.general.string = eintrag.text } label: { Label("Kopieren", systemImage: "doc.on.doc") } }
                    if let f = eintrag.frage {
                        Text(f.text).font(.body.weight(.semibold)).padding(.top, 4)
                        if let w = antworten { AntwortKnoepfe(optionen: f.optionen, waehle: w).padding(.top, 2) }
                    }
                }
                .padding(.trailing, 24)
            }
        }
    }
}

/// Novas Antwort, wie in hochwertigen Chat-Apps: frei auf dem Hintergrund, Absätze, Aufzählungen mit Punkten, Überschriften dezent fett.
struct AntwortText: View {
    let text: String
    private enum Block: Hashable { case absatz(String), punkt(String), titel(String) }

    private var bloecke: [Block] {
        var aus: [Block] = [], absatz: [String] = []
        func schliesse() { if !absatz.isEmpty { aus.append(.absatz(absatz.joined(separator: "\n"))); absatz = [] } }
        for roh in text.components(separatedBy: "\n") {
            let z = roh.trimmingCharacters(in: .whitespaces)
            if z.isEmpty { schliesse(); continue }
            if z.hasPrefix("- ") || z.hasPrefix("* ") || z.hasPrefix("• ") { schliesse(); aus.append(.punkt(String(z.dropFirst(2)))); continue }
            if z.hasPrefix("#") { schliesse(); aus.append(.titel(z.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))); continue }
            absatz.append(z)
        }
        schliesse()
        return aus
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(bloecke.enumerated()), id: \.offset) { _, b in
                switch b {
                case .absatz(let t): Text(markdown(t)).font(.system(size: 17)).lineSpacing(4)
                case .titel(let t): Text(markdown(t)).font(.headline).padding(.top, 4)
                case .punkt(let t):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(.white.opacity(0.7)).frame(width: 5, height: 5).offset(y: -3)
                        Text(markdown(t)).font(.system(size: 17)).lineSpacing(4)
                    }
                    .padding(.leading, 2)
                }
            }
        }
        .foregroundStyle(Color(white: 0.93))
        .textSelection(.enabled)
        .tint(Color(red: 0.55, green: 0.78, blue: 1))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Antworttext mit einfacher Formatierung. Links bleiben nur antippbar, wenn sie normale https-Adressen sind
/// (Antworten können Inhalte aus dem Netz enthalten – keine tel:, sms:, shortcuts: oder App-Links).
/// Für Vorschauen: Formatierungszeichen weg (** __ ` # - am Zeilenanfang).
func ohneFormatierung(_ s: String) -> String {
    var t = s.replacingOccurrences(of: #"(\*\*|__|`)"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(?m)^\s*(#+|[-*•])\s+"#, with: "", options: .regularExpression)
    return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
}

func markdown(_ s: String) -> AttributedString {
    var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    for lauf in a.runs {
        if let u = lauf.link, u.scheme?.lowercased() != "https" { a[lauf.range].link = nil }
    }
    return a
}

/// Einheitlicher Grund für alle Seiten (Basti: „eher einheitlich hell“): derselbe Himmel wie auf Heute,
/// nur ganz leicht abgedunkelt, damit längere Texte gut lesbar bleiben.
struct ProjektGrund: View {
    @Environment(NovaStand.self) private var stand
    var body: some View {
        Himmel(lage: stand.start.wetter?.lage)
            .overlay(Color.black.opacity(0.12).ignoresSafeArea())
    }
}

struct DenktPunkte: View {
    @State private var an = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle().frame(width: 7, height: 7).opacity(an ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: an)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Capsule().fill(.white.opacity(0.1)))
        .onAppear { an = true }
        .accessibilityLabel("Nova denkt nach")
    }
}

// MARK: Meldungen (Ergebnisse der Routinen)

struct MeldungenAnsicht: View {
    let verlauf: [Eintrag]
    let routinen: [Routine]
    let wolke: [String: WolkeStand]

    private var ergebnisse: [Eintrag] { verlauf.filter { $0.wer == "routine" }.reversed() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                let laeufe = routinen.compactMap { r in r.wolke.flatMap { wolke[$0] }.map { (r, $0) } }
                if !laeufe.isEmpty {
                    Abschnitt("Zuletzt gelaufen")
                    GlasGruppe {
                        ForEach(Array(laeufe.enumerated()), id: \.offset) { i, paar in
                            let r = paar.0, w = paar.1
                            Zeile(trenner: i > 0) {
                                Kachel(symbol: w.status == "SUCCEEDED" ? "checkmark" : w.status == nil ? "clock" : "exclamationmark",
                                       farbe: w.status == "SUCCEEDED" ? .green : w.status == nil ? .gray : .orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).font(.body.weight(.semibold))
                                    Text(w.last_fired_at.flatMap(Zeit.lies).map { "zuletzt " + Zeit.relativ($0) } ?? "noch nicht gelaufen")
                                        .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                                }
                            }
                        }
                    }
                }
                Abschnitt("Ergebnisse")
                if ergebnisse.isEmpty {
                    Text("Noch keine Meldungen von Routinen.").foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 4)
                }
                ForEach(ergebnisse) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        if let d = Zeit.lies(e.zeit) {
                            Text(Zeit.tagUhr(d, lang: true)).font(.caption).foregroundStyle(.white.opacity(0.55))
                        }
                        Text(markdown(e.text)).font(.subheadline)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: Routinen

struct RoutinenAnsicht: View {
    let routinen: [Routine]
    let wolke: [String: WolkeStand]
    @Environment(\.openURL) private var oeffne
    @State private var offen: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                GlasGruppe {
                    ForEach(Array(routinen.enumerated()), id: \.element.id) { i, r in
                        let w = r.wolke.flatMap { wolke[$0] }
                        let an = w?.enabled ?? r.aktiv ?? false
                        VStack(alignment: .leading, spacing: 0) {
                            Zeile(trenner: i > 0) {
                                Kachel(symbol: an ? "clock.arrow.circlepath" : "pause.fill", farbe: an ? .indigo : .gray)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).font(.body.weight(.semibold))
                                    Text(r.wann ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                                }
                                Spacer(minLength: 0)
                                Button { withAnimation(.smooth) { offen = offen == r.id ? nil : r.id } } label: { Image(systemName: "info.circle") }
                                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                                if let id = r.wolke, let u = URL(string: "https://claude.ai/code/routines/" + id) {
                                    Button { oeffne(u) } label: { Image(systemName: "play.fill") }.buttonStyle(.glass).buttonBorderShape(.circle)
                                        .disabled(r.gesperrt == true).accessibilityLabel("\(r.name) starten")
                                }
                            }
                            if offen == r.id {
                                VStack(alignment: .leading, spacing: 6) {
                                    if let t = r.text, !t.isEmpty { Text(t).font(.subheadline) }
                                    if let n = w?.next_run_at.flatMap(Zeit.lies) { Text("Nächster Lauf " + Zeit.relativ(n)).font(.footnote).foregroundStyle(.white.opacity(0.6)) }
                                    Text("Läuft als geplante Aufgabe in deinem Claude-Konto. Starten und Ein/Aus öffnen claude.ai.").font(.footnote).foregroundStyle(.white.opacity(0.5))
                                }
                                .padding(.leading, 62).padding(.trailing, 16).padding(.bottom, 12)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                }
                Text("Neue Routinen legt Claude als geplante Aufgabe an – sag es einfach im Chat.").font(.footnote).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: Notizen (Schmierzettel)

struct NotizenAnsicht: View {
    let projekt: Projekt
    let text: String
    @State private var entwurf = ""
    @State private var geladen = false
    @State private var stand = "Gesichert"
    @State private var speichern: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Schmierzettel", systemImage: "note.text").font(.headline)
                Spacer()
                Text(stand).font(.footnote).foregroundStyle(.white.opacity(0.55)).contentTransition(.opacity)
            }
            TextEditor(text: $entwurf)
                .scrollContentBackground(.hidden)
                .font(.body)
                .padding(12)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .onAppear { if !geladen { entwurf = text; geladen = true } }
        .onChange(of: text) { if !geladen || entwurf.isEmpty { entwurf = text; geladen = true } }
        .onChange(of: entwurf) {
            guard geladen, entwurf != text else { return }
            stand = "…"
            speichern?.cancel()
            speichern = Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled, !Zeit.demo else { return }
                struct Ok: Decodable { var ok: Bool }
                stand = (try? await Dienst.shared.schicke("/api/projekte/\(projekt.id)/notizen", ["text": entwurf], als: Ok.self)) != nil ? "Gesichert" : "Nicht gesichert"
            }
        }
    }
}
