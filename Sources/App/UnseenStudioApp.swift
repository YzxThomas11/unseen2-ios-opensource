import SwiftUI

@main
struct UnseenStudioApp: App {
    @StateObject private var coordinator = WorkspaceCoordinator()
    @ObservedObject private var appearance = AppearanceManager.shared

    var body: some Scene {
        WindowGroup {
            WorkspaceRouter()
                .environmentObject(coordinator)
                .preferredColorScheme(appearance.colorSchemePreference.preferredColorScheme)
        }
    }
}
