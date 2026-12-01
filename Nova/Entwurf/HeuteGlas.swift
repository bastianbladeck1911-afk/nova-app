// Entwurf A „Apple pur“: so, als hätte Apple Nova selbst gebaut – Systemlisten, großer Titel, SF Symbols, Liquid Glass.
#if DEBUG
import SwiftUI

@available(iOS 26.0, *)
struct HeuteGlas: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "cloud.sun.fill")
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 40))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("4°").font(.system(size: 34, weight: .semibold, design: .rounded))
                            Text("Bedeckt · 1° bis 6° · bleibt trocken")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label("Heubach", systemImage: "location.fill")
                            .font(.footnote).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                    }
                    .padding(.vertical, 4)
                }

                Section("Gerade wichtig") {
                    ForEach(Demo.meldungen) { m in
                        NavigationLink { Text(m.titel) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: m.symbol)
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(m.farbe.gradient, in: .rect(cornerRadius: 7))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.titel).font(.body.weight(.medium))
                                    Text(m.text).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Heute") {
                    ForEach(Demo.termine) { t in
                        HStack(spacing: 12) {
                            Capsule().fill(t.farbe).frame(width: 4, height: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.titel).font(.body)
                                if let o = t.ort { Text(o).font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(t.zeit).font(.subheadline.weight(.medium)).monospacedDigit()
                                Text(t.ende).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }

                Section("Erinnerungen") {
                    ForEach(Demo.erinnerungen) { e in
                        HStack(spacing: 12) {
                            Image(systemName: "circle")
                                .font(.title2).foregroundStyle(e.ueberfaellig ? Color.orange : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.titel)
                                Text(e.wann).font(.subheadline).foregroundStyle(e.ueberfaellig ? Color.orange : Color.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Guten Morgen")
            .navigationSubtitle("Dienstag, 1. Dezember")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { Image(systemName: "gearshape") }
                }
            }
        }
    }
}
#endif
