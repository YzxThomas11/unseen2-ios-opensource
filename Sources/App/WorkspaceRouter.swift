import SwiftUI

struct WorkspaceRouter: View {
    @EnvironmentObject private var coordinator: WorkspaceCoordinator
    @State private var selectedTab: RootTab = .desk

    enum RootTab: Hashable {
        case desk
        case archive
        case community
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DeskView()
                .tabItem { Label("讲义台", systemImage: "doc.text.image") }
                .tag(RootTab.desk)

            ArchiveView()
                .tabItem { Label("讲义库", systemImage: "books.vertical.fill") }
                .tag(RootTab.archive)

            CommunityView()
                .tabItem { Label("社区", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(RootTab.community)

            WorkbenchView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(RootTab.settings)
        }
    }
}
