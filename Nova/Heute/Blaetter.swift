// Blätter der Heute-Seite: was hinter einer Meldung steckt, Erinnerung bearbeiten, Wetter im Detail, Apples Termin-Editor.
import SwiftUI
import EventKit
import EventKitUI

struct MeldungBlatt: View {
    let meldung: Meldung
    var bearbeite: (Termin) -> Void
    @Environment(\.dismiss) private var zu
    @Environment(\.openURL) private var oeffne
    @Environment(NovaStand.self) private var stand

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Kachel(symbol: meldung.symbol, farbe: meldung.farbe, groesse: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meldung.titel).font(.headline)
                            Text(meldung.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                inhalt
            }
            .navigationTitle("Gerade wichtig").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var inhalt: some View {
        switch meldung.ziel {
        case .termin(let t):
            Section {
                LabeledContent("Beginn", value: t.start.formatted(.dateTime.weekday(.wide).hour().minute()))
                LabeledContent("Ende", value: Zeit.uhr(t.schluss))
                if let o = t.ort, !o.isEmpty { LabeledContent("Ort", value: o) }
                if let k = t.kalender { LabeledContent("Kalender", value: k) }
            }
            Section {
                if let o = t.ort, !o.isEmpty, let u = URL(string: "maps://?daddr=" + (o.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")) {
                    Button { oeffne(u) } label: { Label("Route in Karten", systemImage: "car.fill") }
                }
                if stand.darfKalender {
                    Button { zu(); bearbeite(t) } label: { Label("Termin bearbeiten", systemImage: "pencil") }
                }
            }
        case .erinnerungen(let liste):
            Section("Überfällig") {
                ForEach(liste) { e in
                    Button { stand.erledige(e); if liste.count == 1 { zu() } } label: {
                        HStack {
                            Image(systemName: "circle").foregroundStyle(.orange)
                            Text(e.titel).foregroundStyle(.primary)
                            Spacer()
                            if let d = e.datum { Text(d.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        case .app(let a):
            Section {
                Text("In TestFlight liegt Build \(a.build). Auf diesem iPhone läuft Build \(a.hat).")
                if let u = URL(string: a.link) { Button { oeffne(u) } label: { Label("TestFlight öffnen", systemImage: "arrow.down.app") } }
            }
        case .wetter(let w):
            Section { Text("Heute \(w.min)° bis \(w.max)°, Regenrisiko \(w.regen) %.") }
        case .server(let w):
            Section { Text(w.text) }
        }
    }
}

struct ErinnerungBlatt: View {
    let erinnerung: Erinnerung
    @Environment(\.dismiss) private var zu
    @Environment(NovaStand.self) private var stand
    @State private var titel = ""
    @State private var mitDatum = false
    @State private var datum = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Titel", text: $titel, axis: .vertical) }
                Section {
                    Toggle("Fällig", isOn: $mitDatum.animation())
                    if mitDatum { DatePicker("Wann", selection: $datum) }
                }
                if let l = erinnerung.liste { Section { LabeledContent("Liste", value: l) } }
                Section {
                    Button("Als erledigt markieren") { stand.erledige(erinnerung); zu() }
                    Button("Erinnerung löschen", role: .destructive) { stand.loesche(erinnerung); zu() }
                }
            }
            .navigationTitle("Erinnerung").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { zu() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { stand.aendere(erinnerung, titel: titel, faellig: mitDatum ? datum : nil); zu() }
                        .disabled(titel.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { titel = erinnerung.titel; mitDatum = erinnerung.datum != nil; datum = erinnerung.datum ?? Date() }
        }
        .presentationDetents([.medium, .large])
    }
}

struct WetterBlatt: View {
    @Environment(NovaStand.self) private var stand
    @Environment(\.dismiss) private var zu

    var body: some View {
        NavigationStack {
            List {
                if let w = stand.start.wetter {
                    Section {
                        HStack(spacing: 16) {
                            Image(systemName: wetterSymbol(w.lage)).symbolRenderingMode(.multicolor).font(.system(size: 44))
                            VStack(alignment: .leading) {
                                Text("\(w.jetzt)°").font(.system(size: 44, weight: .thin, design: .rounded))
                                Text(w.lage.prefix(1).uppercased() + w.lage.dropFirst() + " in " + w.ort).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section("Heute") {
                        LabeledContent("Temperatur", value: "\(w.min)° bis \(w.max)°")
                        LabeledContent("Regenrisiko", value: "\(w.regen) %")
                        if let s = w.sonnenuntergang { LabeledContent("Sonnenuntergang", value: s + " Uhr") }
                    }
                    if let m = w.morgen { Section("Morgen") { Text(m.prefix(1).uppercased() + m.dropFirst()) } }
                    Section { Text("Wetter von Open-Meteo für deinen aktuellen Standort.").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Wetter").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Apples eigener Termin-Editor (wie in der Kalender-App). Ohne Termin: neuer Termin.
struct TerminEditor: UIViewControllerRepresentable {
    let termin: Termin?
    var fertig: () -> Void

    func makeCoordinator() -> Lotse { Lotse(fertig: fertig) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let v = EKEventEditViewController()
        let speicher = Zugriff.shared.speicher
        v.eventStore = speicher
        if let t = termin, let e = speicher.event(withIdentifier: t.id) {
            v.event = e
        } else {
            let e = EKEvent(eventStore: speicher)
            var k = Calendar.current.dateComponents([.year, .month, .day, .hour], from: Date().addingTimeInterval(3600))
            k.minute = 0
            e.startDate = Calendar.current.date(from: k) ?? Date()
            e.endDate = e.startDate.addingTimeInterval(3600)
            e.calendar = speicher.defaultCalendarForNewEvents
            v.event = e
        }
        v.editViewDelegate = context.coordinator
        return v
    }

    func updateUIViewController(_ v: EKEventEditViewController, context: Context) {}

    final class Lotse: NSObject, EKEventEditViewDelegate {
        let fertig: () -> Void
        init(fertig: @escaping () -> Void) { self.fertig = fertig }
        func eventEditViewController(_ c: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            fertig()                                     // die Ansicht schließt das Blatt selbst
        }
    }
}
