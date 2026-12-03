import SwiftUI

@main
struct ReliefApp: App {
    @UIApplicationDelegateAdaptor(AppDelegat.self) private var delegat

    var body: some Scene {
        WindowGroup {
            Hauptansicht()
        }
    }
}
