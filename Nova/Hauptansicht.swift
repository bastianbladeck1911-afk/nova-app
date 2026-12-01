// Die App: Heute, Projekte und Frag Nova in der Glas-Tab-Leiste von iOS 26.
import SwiftUI

enum Bereich: String { case heute, projekte, frag }

struct Hauptansicht: View {
    @Environment(NovaStand.self) private var stand
    @Environment(\.scenePhase) private var phase
    @State private var bereich: Bereich = Hauptansicht.startBereich

    var body: some View {
        TabView(selection: $bereich) {
            Tab("Heute", systemImage: "sun.horizon.fill", value: .heute) { HeuteAnsicht() }
            Tab("Projekte", systemImage: "square.stack.fill", value: .projekte) { ProjekteAnsicht() }
            Tab("Frag Nova", systemImage: "sparkle.magnifyingglass", value: .frag, role: .search) { FragAnsicht() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(.white)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: bereich)
        .task { await stand.aktualisiere() }
        .onChange(of: phase) { if phase == .active { Task { await stand.aktualisiere() } } }
        .alert("Nova", isPresented: Binding(get: { stand.hinweis != nil }, set: { if !$0 { stand.hinweis = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(stand.hinweis ?? "") }
    }

    /// Für die Bilder aus dem Simulator: „-Bereich projekte“ öffnet gleich diesen Tab.
    private static var startBereich: Bereich {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-Bereich"), i + 1 < a.count else { return .heute }
        return Bereich(rawValue: a[i + 1]) ?? .heute
    }
}
