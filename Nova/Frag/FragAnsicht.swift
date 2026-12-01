// Frag Nova: das Suchfeld unten (wie in Apples Apps), dazu Kamera, Fotos und Sprechen. Antworten erscheinen Wort für Wort.
import SwiftUI
import PhotosUI

struct Frage: Identifiable {
    let id = UUID()
    let text: String
    let bild: UIImage?
    var antwort = ""
    var status = "denkt nach"
    var fertig = false
}

struct FragAnsicht: View {
    @State private var suche = ""
    @State private var fragen: [Frage] = []
    @State private var bild: UIImage?
    @State private var fotoAuswahl: PhotosPickerItem?
    @State private var kamera = false
    @State private var hoert = false
    @State private var still: Task<Void, Never>?
    @State private var gesendet = 0

    var body: some View {
        NavigationStack {
            ScrollViewReader { leser in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if fragen.isEmpty { leer }
                        ForEach(fragen) { f in FrageKarte(frage: f).id(f.id) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: fragen.last?.antwort) { if let l = fragen.last { leser.scrollTo(l.id, anchor: .bottom) } }
            }
            .background { Himmel(lage: nil, gedimmt: true) }
            .navigationTitle("Frag Nova")
            .searchable(text: $suche, prompt: bild == nil ? "Frag Nova …" : "Frag etwas zum Foto …")
            .onSubmit(of: .search) { Task { await frage() } }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { kamera = true } label: { Image(systemName: "camera") }.accessibilityLabel("Foto aufnehmen")
                    PhotosPicker(selection: $fotoAuswahl, matching: .images) { Image(systemName: "photo") }.accessibilityLabel("Foto wählen")
                    Button { hoert ? diktatAus(senden: true) : diktatAn() } label: {
                        Image(systemName: hoert ? "waveform" : "mic").symbolEffect(.variableColor.iterative, isActive: hoert)
                    }
                    .tint(hoert ? .red : nil).accessibilityLabel(hoert ? "Zuhören beenden" : "Sprechen")
                }
            }
            .safeAreaInset(edge: .top) { if let b = bild { anhang(b) } }
            .fullScreenCover(isPresented: $kamera) { Kamera { bild = $0 }.ignoresSafeArea() }
            .onChange(of: fotoAuswahl) {
                Task { if let d = try? await fotoAuswahl?.loadTransferable(type: Data.self), let i = UIImage(data: d) { bild = i }; fotoAuswahl = nil }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: gesendet)
            .sensoryFeedback(.start, trigger: hoert)
        }
        .foregroundStyle(.white)
        .onDisappear { if hoert { diktatAus(senden: false) } }
    }

    private var leer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Was möchtest du wissen?").font(.title2.weight(.semibold)).padding(.top, 12)
            ForEach(["Wie wird das Wetter am Wochenende?", "Was steht morgen an?", "Wie lange brauche ich nach Stuttgart?"], id: \.self) { b in
                Button { suche = b; Task { await frage() } } label: {
                    Label(b, systemImage: "sparkle").frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
            Text("Tipp: Mit der Kamera oben kannst du Nova ein Foto zeigen, mit dem Mikrofon einfach sprechen.")
                .font(.footnote).foregroundStyle(.white.opacity(0.6)).padding(.top, 4)
        }
    }

    private func anhang(_ b: UIImage) -> some View {
        HStack(spacing: 12) {
            Image(uiImage: b).resizable().scaledToFill().frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 10))
            Text("Foto angehängt").font(.subheadline)
            Spacer()
            Button { withAnimation { bild = nil } } label: { Image(systemName: "xmark.circle.fill").font(.title3) }.buttonStyle(.plain)
                .accessibilityLabel("Foto entfernen")
        }
        .padding(10).glassEffect(.regular, in: .rect(cornerRadius: 18)).padding(.horizontal, 16)
    }

    private func frage() async {
        let t = suche.trimmingCharacters(in: .whitespacesAndNewlines)
        let foto = bild
        guard !t.isEmpty || foto != nil else { return }
        suche = ""; bild = nil; gesendet += 1
        withAnimation(.smooth) { fragen.append(Frage(text: t.isEmpty ? "Was ist auf dem Foto?" : t, bild: foto)) }
        let i = fragen.count - 1
        var daten: [String: Any] = ["text": t]
        if let f = foto, let d = verkleinert(f) { daten["bild"] = "data:image/jpeg;base64," + d.base64EncodedString() }
        do {
            for try await s in Dienst.shared.strom("/api/frag", daten) {
                switch s {
                case .teil(let w): fragen[i].antwort += w; fragen[i].status = "antwortet"
                case .status(let x): if x == "sucht" { fragen[i].status = "sucht im Netz" }
                case .fertig: break
                }
            }
        } catch {
            if fragen[i].antwort.isEmpty { fragen[i].antwort = error.localizedDescription }
        }
        fragen[i].fertig = true
    }

    private func verkleinert(_ b: UIImage) -> Data? {
        let f = min(1, 1600 / max(b.size.width, b.size.height))
        let groesse = CGSize(width: b.size.width * f, height: b.size.height * f)
        let neu = UIGraphicsImageRenderer(size: groesse).image { _ in b.draw(in: CGRect(origin: .zero, size: groesse)) }
        return neu.jpegData(compressionQuality: 0.82)
    }

    // MARK: Sprechen
    private func diktatAn() {
        hoert = true; suche = ""
        Zugriff.shared.diktatZiel = { d in
            if let f = d["fehler"] as? String { diktatAus(senden: false); suche = f; return }
            if let t = d["text"] as? String { suche = t }
            still?.cancel()
            if d["fertig"] as? Bool == true { diktatAus(senden: true); return }
            still = Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if !Task.isCancelled { diktatAus(senden: true) } }
        }
        Task { await Zugriff.shared.diktatStart() }
        still = Task { try? await Task.sleep(nanoseconds: 8_000_000_000); if !Task.isCancelled { diktatAus(senden: true) } }
    }

    private func diktatAus(senden: Bool) {
        guard hoert else { return }
        hoert = false; still?.cancel()
        Zugriff.shared.diktatZiel = nil
        Zugriff.shared.diktatStopp()
        if senden, !suche.trimmingCharacters(in: .whitespaces).isEmpty { Task { await frage() } }
    }
}

struct FrageKarte: View {
    let frage: Frage
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let b = frage.bild {
                Image(uiImage: b).resizable().scaledToFill().frame(maxWidth: .infinity, maxHeight: 200).clipShape(.rect(cornerRadius: 14))
            }
            Text(frage.text).font(.headline)
            if frage.antwort.isEmpty {
                HStack(spacing: 8) { ProgressView().tint(.white); Text(frage.status).foregroundStyle(.white.opacity(0.7)) }
            } else {
                Text(markdown(frage.antwort)).textSelection(.enabled).tint(.white)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

/// Die iPhone-Kamera (Apples Aufnahme-Ansicht).
struct Kamera: UIViewControllerRepresentable {
    var aufgenommen: (UIImage) -> Void
    @Environment(\.dismiss) private var zu

    func makeCoordinator() -> Lotse { Lotse(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let v = UIImagePickerController()
        v.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: UIImagePickerController, context: Context) {}

    final class Lotse: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let eltern: Kamera
        init(_ e: Kamera) { eltern = e }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let b = info[.originalImage] as? UIImage { eltern.aufgenommen(b) }
            eltern.zu()
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { eltern.zu() }
    }
}
