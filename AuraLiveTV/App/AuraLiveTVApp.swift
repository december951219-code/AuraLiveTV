import SwiftUI

@main
struct AuraLiveTVApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}

/// Angel Live 风格顶部导航主框架（首页、分区、收藏、搜索、历史、设置）
struct RootTabView: View {
    enum MainTab: Hashable {
        case home
        case browse
        case favorites
        case search
        case history
        case settings
    }

    @State private var selectedTab: MainTab = .home
    @State private var browsePlatform: LivePlatform = .bilibili
    @State private var activeRoom: LiveRoom?

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(
                onOpenRoom: { room in
                    activeRoom = room
                },
                onSelectPlatform: { platform in
                    browsePlatform = platform
                    selectedTab = .browse
                }
            )
            .tag(MainTab.home)
            .tabItem {
                Label("首页", systemImage: "house.fill")
            }

            PlatformBrowseView(selectedPlatform: $browsePlatform) { room in
                activeRoom = room
            }
            .tag(MainTab.browse)
            .tabItem {
                Label("分区", systemImage: "square.grid.2x2.fill")
            }

            FavoritesView { room in
                activeRoom = room
            }
            .tag(MainTab.favorites)
            .tabItem {
                Label("收藏", systemImage: "heart.fill")
            }

            SearchView { room in
                activeRoom = room
            }
            .tag(MainTab.search)
            .tabItem {
                Label("搜索", systemImage: "magnifyingglass")
            }

            HistoryView { room in
                activeRoom = room
            }
            .tag(MainTab.history)
            .tabItem {
                Label("历史", systemImage: "clock.fill")
            }

            SettingsView()
                .tag(MainTab.settings)
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
        }
        .fullScreenCover(item: $activeRoom) { room in
            LivePlayerView(room: room)
        }
    }
}
