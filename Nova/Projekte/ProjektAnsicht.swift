// Ein Projekt: Chat (Antworten erscheinen Wort für Wort), Meldungen der Routinen, Routinen und der Schmierzettel.
import SwiftUI

enum Reiter: String, CaseIterable, Identifiable {
    case chat = "Chat", meldungen = "Meldungen", routinen = "Routinen", notizen = "Notizen"
    var id: String { rawValue }
}

struct ProjektAnsicht: View {
    let projekt: Projekt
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

            Group {
                switch reiter {
                case .chat: ChatAnsicht(projekt: projekt, verlauf: detail?.verlauf ?? [], neu: lade)
                case .meldungen: MeldungenAnsicht(verlauf: detail?.verlauf ?? [], routinen: detail?.routinen ?? [], wolke: wolke)
                case .routinen: RoutinenAnsicht(routinen: detail?.routinen ?? [], wolke: wolke)
                case .notizen: NotizenAnsicht(projekt: projekt, text: detail?.notizen ?? "")
                }
            }
            .frame(maxHeight: .infinity)
            .refreshable { await lade() }
        }
        .background { Himmel(lage: nil, gedimmt: true) }
        .navigationTitle(projekt.name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: reiter)
        .task { await lade() }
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
    let verlauf: [Eintrag]
    var neu: () async -> Void
    @State private var eigene: [Eintrag] = []
    @State private var text = ""
    @State private var antwortet = false
    @State private var gesendet = 0
    @FocusState private var tippt: Bool

    private var alle: [Eintrag] {
        let basis = verlauf.filter { $0.wer != "routine" }
        return basis + eigene.filter { e in !basis.contains { $0.wer == e.wer && $0.text == e.text } }
    }

    var body: some View {
        ScrollViewReader { leser in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if alle.isEmpty {
                        ContentUnavailableView("Schreib Nova", systemImage: "bubble.left.and.text.bubble.right",
                                               description: Text("Frag etwas zu \(projekt.name) oder gib einen Auftrag."))
                            .padding(.top, 40)
                    }
                    ForEach(Array(alle.enumerated()), id: \.offset) { i, e in
                        Blase(eintrag: e, zeigeZeit: zeigeZeit(i))
                            .id(i)
                    }
                    if antwortet && (alle.last?.wer != "nova" || alle.last?.text.isEmpty == true) {
                        HStack { DenktPunkte(); Spacer() }.padding(.leading, 4).id("denkt")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: alle.count) { withAnimation(.smooth) { leser.scrollTo(alle.count - 1, anchor: .bottom) } }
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
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Nachricht an Nova", text: $text, axis: .vertical)
                .lineLimit(1...6).focused($tippt)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            Button { Task { await sende() } } label: {
                Image(systemName: antwortet ? "ellipsis" : "arrow.up").font(.body.weight(.bold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.circle)
            .disabled(antwortet || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Senden")
        }
        .padding(.horizontal, 12).padding(.bottom, 8).padding(.top, 4)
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
    private var meine: Bool { eintrag.wer == "du" }

    var body: some View {
        VStack(alignment: meine ? .trailing : .leading, spacing: 4) {
            if zeigeZeit, let d = Zeit.lies(eintrag.zeit) {
                Text(d.formatted(.dateTime.weekday(.abbreviated).hour().minute())).font(.caption2).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
            }
            HStack {
                if meine { Spacer(minLength: 50) }
                Group {
                    if eintrag.text.isEmpty { DenktPunkte() }
                    else { Text(markdown(eintrag.text)).textSelection(.enabled) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background { if meine { RoundedRectangle(cornerRadius: 20).fill(Color.accentColor.gradient) } }
                .glassEffect(meine ? .identity : .regular, in: .rect(cornerRadius: 20))
                if !meine { Spacer(minLength: 50) }
            }
        }
    }
}

/// Antworttext mit einfacher Formatierung. Links bleiben nur antippbar, wenn sie normale https-Adressen sind
/// (Antworten können Inhalte aus dem Netz enthalten – keine tel:, sms:, shortcuts: oder App-Links).
func markdown(_ s: String) -> AttributedString {
    var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    for lauf in a.runs {
        if let u = lauf.link, u.scheme?.lowercased() != "https" { a[lauf.range].link = nil }
    }
    return a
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
        .padding(.horizontal, 14).padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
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
                            Text(d.formatted(.dateTime.weekday(.wide).day().month().hour().minute())).font(.caption).foregroundStyle(.white.opacity(0.55))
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
