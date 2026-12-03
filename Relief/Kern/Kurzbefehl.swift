import AppIntents

/// Dieselbe Aktion wie auf der Uhr, damit Kurzbefehle sie auch am iPhone kennt: öffnet Nova und hört sofort zu.
struct MitNovaSprechen: AppIntent {
    static let title: LocalizedStringResource = "Mit Nova sprechen"
    static let description = IntentDescription("Öffnet Nova. Nova hört sofort zu.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .novaSprechen, object: nil)
        return .result()
    }
}

struct NovaKurzbefehle: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MitNovaSprechen(), phrases: ["Mit \(.applicationName) sprechen", "\(.applicationName) zuhören"],
                    shortTitle: "Mit Nova sprechen", systemImageName: "mic.fill")
    }
}
