// „Mit Nova sprechen“ auch in der iPhone-App: Kurzbefehle werden am iPhone angelegt und auf die Uhr übertragen –
// die Aktion muss deshalb auf beiden Geräten bekannt sein (gleicher Name). Auf der Uhr nimmt sie sofort auf, am iPhone öffnet sie „Frag Nova“.
import AppIntents
import Foundation

struct MitNovaSprechen: AppIntent {
    static let title: LocalizedStringResource = "Mit Nova sprechen"
    static let description = IntentDescription("Öffnet Nova. Auf der Apple Watch hört Nova sofort zu.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .novaFragOeffnen, object: nil)
        return .result()
    }
}

extension Notification.Name {
    static let novaFragOeffnen = Notification.Name("novaFragOeffnen")
}
