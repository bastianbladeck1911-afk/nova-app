import SwiftUI

/// Nova OS – Schlüsseltest: Schlüssel im iPhone anlegen, beim Nova-Server anmelden, mit Face ID unterschreiben.
/// Nur ein Test; der Schlüssel hat noch keine Rechte.
struct SchluesselAnsicht: View {
    @Environment(\.dismiss) private var schliessen
    @State private var stand: ProbeStand? = nil
    @State private var vorhanden = Schluessel.probe.vorhanden
    @State private var meldungen: [(Bool, String)] = []
    @State private var arbeitet = false
    private let geraet = "iphone"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Hier prüfen wir, ob dein iPhone Freigaben sicher unterschreiben kann. Der Schlüssel bleibt im iPhone und hat noch keine Rechte.")
                        .font(.subheadline).foregroundStyle(Color.secondary)
                }
                if !Schluessel.verfuegbar {
                    Section { Text("Dieses Gerät hat keinen sicheren Schlüsselspeicher.").foregroundStyle(Color.red) }
                }
                Section("1. Schlüssel") {
                    Zeile(ok: vorhanden, text: vorhanden ? "Im iPhone angelegt" : "Noch keiner")
                    if !vorhanden {
                        Button("Schlüssel anlegen") { los { _ = try Schluessel.probe.anlegen(); vorhanden = true; return (true, "Schlüssel angelegt") } }
                    }
                }
                Section {
                    let angemeldet = stand?.geraete.contains(geraet) ?? false
                    Zeile(ok: angemeldet, text: angemeldet ? "Beim Nova-Server angemeldet" : "Noch nicht angemeldet")
                    if vorhanden && !angemeldet {
                        Button("Beim Nova-Server anmelden") {
                            los {
                                guard let k = Schluessel.probe.oeffentlich else { return (false, "Schlüssel nicht lesbar") }
                                let a = try await Schluesselprobe.anmelden(geraet: geraet, k)
                                return (a.ok, a.ok ? "Angemeldet" : (a.fehler ?? "Abgelehnt"))
                            }
                        }
                    }
                } header: { Text("2. Anmelden") } footer: {
                    if stand?.fenster_offen == false { Text("Anmelden geht nur, wenn Nova es gerade erlaubt. Sag mir Bescheid, dann öffne ich es.") }
                }
                Section {
                    Button("Mit Face ID unterschreiben") {
                        los { let a = try await Schluesselprobe.probe(geraet: geraet, verfaelschen: false)
                              return (a.ok, a.ok ? "Echt: Nova hat die Unterschrift angenommen" : "Abgelehnt: \(a.fehler ?? "?")") }
                    }
                    Button("Fälschung testen") {
                        los { let a = try await Schluesselprobe.probe(geraet: geraet, verfaelschen: true)
                              return (!a.ok, a.ok ? "FEHLER: Fälschung wurde angenommen" : "Gut: Fälschung abgelehnt (\(a.fehler ?? "?"))") }
                    }
                } header: { Text("3. Test") } footer: {
                    Text("„Fälschung testen“ unterschreibt echt und ändert danach den Text. Nova muss das ablehnen.")
                }
                .disabled(!vorhanden || !(stand?.geraete.contains(geraet) ?? false))
                if !meldungen.isEmpty {
                    Section("Ergebnis") { ForEach(meldungen.indices, id: \.self) { i in Zeile(ok: meldungen[i].0, text: meldungen[i].1) } }
                }
            }
            .disabled(arbeitet)
            .navigationTitle("Schlüsseltest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
            .refreshable { await lade() }
            .task { await lade() }
        }
    }

    private func lade() async { stand = try? await Schluesselprobe.stand() }

    private func los(_ schritt: @escaping () async throws -> (Bool, String)) {
        arbeitet = true
        Task {
            do { meldungen.insert(try await schritt(), at: 0) }
            catch { meldungen.insert((false, "Fehler: \(error.localizedDescription)"), at: 0) }
            await lade(); arbeitet = false
        }
    }

    private struct Zeile: View {
        let ok: Bool; let text: String
        var body: some View {
            Label(text, systemImage: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? Color.green : Color.secondary)
        }
    }
}
