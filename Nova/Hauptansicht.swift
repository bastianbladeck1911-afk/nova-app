// Die App: Heute, Projekte und Frag Nova in der Glas-Tab-Leiste von iOS 26.
import SwiftUI

enum Bereich: String { case heute, projekte, frag }

/// Wechsel zwischen Heute und Projekte per Wischen (die Tab-Leiste selbst kann nicht wischen).
struct BereichWechsel: EnvironmentKey { static let defaultValue: (Bereich) -> Void = { _ in } }
extension EnvironmentValues {
    var wechsleBereich: (Bereich) -> Void {
        get { self[BereichWechsel.self] }
        set { self[BereichWechsel.self] = newValue }
    }
}

/// Waagerechtes Wischen, das nicht mit dem Scrollen der Zeitleiste kollidiert.
struct WischWechsel: ViewModifier {
    let nachLinks: Bereich?, nachRechts: Bereich?
    @Environment(\.wechsleBereich) private var wechsle
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 30, coordinateSpace: .global).onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                guard abs(dx) > 90, abs(dx) > abs(dy) * 1.8, !Zeitleiste.wirdGezogen, v.startLocation.x > 24 else { return }
                if dx < 0, let z = nachLinks { wechsle(z) } else if dx > 0, let z = nachRechts { wechsle(z) }
            })
    }
}
extension View {
    func wischWechsel(links: Bereich? = nil, rechts: Bereich? = nil) -> some View { modifier(WischWechsel(nachLinks: links, nachRechts: rechts)) }
}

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
        .environment(\.wechsleBereich) { z in withAnimation(.smooth) { bereich = z } }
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
