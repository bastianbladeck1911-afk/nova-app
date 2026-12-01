// Die App: Heute, Projekte und Frag Nova in der Glas-Tab-Leiste von iOS 26.
import SwiftUI

enum Bereich: String { case heute, zuhause, projekte, frag }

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
                guard abs(dx) > 110, abs(dx) > abs(dy) * 2, !Zeitleiste.wirdGezogen, v.startLocation.x > 24 else { return }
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

    @State private var zug: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let oben = geo.safeAreaInsets.top, unten = geo.safeAreaInsets.bottom
            let breite = min(geo.size.width * 0.88, 420)
            let offen = stand.aktivitaetOffen
            let x = offen ? min(0, zug) : -breite + max(0, zug)
            ZStack(alignment: .leading) {
                tabs
                    .scaleEffect(offen ? 0.96 : 1).blur(radius: offen ? 2 : 0)
                // dunkler Schleier: antippen schließt
                Color.black.opacity(Double(max(0, min(1, (breite + x) / breite))) * 0.45)
                    .ignoresSafeArea()
                    .allowsHitTesting(offen)
                    .onTapGesture { schliesse() }
                // Wischbereich am linken Rand
                Color.clear.frame(width: 18).contentShape(.rect).ignoresSafeArea()
                    .allowsHitTesting(!offen)
                    .gesture(DragGesture(minimumDistance: 8).onChanged { zug = max(0, $0.translation.width) }
                        .onEnded { v in withAnimation(.smooth(duration: 0.35)) { stand.aktivitaetOffen = v.translation.width > breite * 0.3 || v.predictedEndTranslation.width > breite * 0.6; zug = 0 } })
                AktivitaetAnsicht(schliessen: schliesse, oeffne: oeffneProjekt)
                    .padding(.top, oben + 6).padding(.bottom, unten)          // frei von Uhrzeit und Dynamic Island
                    .frame(width: breite).frame(maxHeight: .infinity)
                    .background(ProjektGrund())
                    .clipShape(.rect(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 34, topTrailingRadius: 34))
                    .shadow(color: .black.opacity(0.5), radius: 30)
                    .offset(x: x)
                    // geschlossen unsichtbar: sonst blitzt beim Start (Breite noch 0) der farbige Rand der Schublade links auf
                    .opacity(offen || zug > 0 ? 1 : 0)
                    .allowsHitTesting(offen)
                    .gesture(DragGesture(minimumDistance: 12).onChanged { zug = min(0, $0.translation.width) }
                        .onEnded { v in withAnimation(.smooth(duration: 0.35)) { if v.translation.width < -breite * 0.25 { stand.aktivitaetOffen = false }; zug = 0 } })
                    .ignoresSafeArea(edges: .bottom)
            }
            .animation(.smooth(duration: 0.35), value: offen)
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .light), trigger: stand.aktivitaetOffen)
        .onOpenURL { u in                                    // nova://projekt/<id> aus der Dynamic Island oder dem Sperrbildschirm
            if u.scheme == "nova", u.host == "projekt", let pid = u.pathComponents.dropFirst().first { oeffneProjekt(pid) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .novaFragOeffnen)) { _ in schliesse(); bereich = .frag }
        .onReceive(NotificationCenter.default.publisher(for: .novaKlingel)) { n in
            schliesse(); bereich = .zuhause                     // Klingel-Mitteilung: Zuhause zeigen, bei „Tür öffnen“ gleich Face ID
            if n.object as? Bool == true { Task { await Haus.shared.lade(); await Haus.shared.oeffneTuer() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .novaOeffneProjekt)) { n in
            if let pid = n.object as? String { oeffneProjekt(pid) }      // Mitteilung angetippt
        }
        .task {                                             // Aktivität aktuell halten: schnell, solange Nova arbeitet
            while !Task.isCancelled {
                await stand.ladeAuftraege()
                try? await Task.sleep(nanoseconds: (stand.laeuftEtwas || stand.aktivitaetOffen ? 3 : 20) * 1_000_000_000)
            }
        }
    }

    private func schliesse() { withAnimation(.smooth(duration: 0.35)) { stand.aktivitaetOffen = false } }

    private func oeffneProjekt(_ pid: String) {
        schliesse()
        bereich = .projekte
        stand.oeffne(pid)
    }

    private var tabs: some View {
        TabView(selection: $bereich) {
            Tab("Heute", systemImage: "sun.horizon.fill", value: .heute) { HeuteAnsicht() }
            Tab("Zuhause", systemImage: "house.fill", value: .zuhause) { ZuhauseAnsicht() }
            Tab("Projekte", systemImage: "square.stack.fill", value: .projekte) { ProjekteAnsicht() }
            Tab("Frag Nova", systemImage: "sparkle.magnifyingglass", value: .frag, role: .search) { FragAnsicht() }
        }
        .tabViewStyle(.sidebarAdaptable)                   // iPad: Seitenleiste, iPhone: Tab-Leiste
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.wechsleBereich) { z in withAnimation(.smooth) { bereich = z } }
        .tint(.white)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: bereich)
        .task { await stand.aktualisiere() }
        .onChange(of: phase) { if phase == .active { Task { await stand.aktualisiere() } } }
        .onReceive(NotificationCenter.default.publisher(for: .novaSync)) { _ in
            Task { await stand.aktualisiere(); await stand.ladeAuftraege() }
        }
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
