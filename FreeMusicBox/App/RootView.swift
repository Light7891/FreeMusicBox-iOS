import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case search, rank, player, library, more
    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return "搜索"
        case .rank: return "排行"
        case .player: return "播放"
        case .library: return "音乐"
        case .more: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .rank: return "chart.bar"
        case .player: return "play.circle"
        case .library: return "heart"
        case .more: return "person"
        }
    }
}

/// 根布局：iPhone 用 TabView，iPad 用 NavigationSplitView（侧边栏 + 详情），
/// 迷你播放条统一贴在内容底部。
struct RootView: View {
    @EnvironmentObject var player: PlayerManager
    @State private var tab: SidebarItem = .search
    @State private var sidebar: SidebarItem? = .search

    var body: some View {
        Group {
            if UIDevice.current.userInterfaceIdiom == .pad {
                splitView
            } else {
                tabView
            }
        }
    }

    // MARK: iPhone

    private var tabView: some View {
        TabView(selection: $tab) {
            SearchView()
                .tabItem { Label(SidebarItem.search.title, systemImage: SidebarItem.search.icon) }
                .tag(SidebarItem.search)
            RankingView()
                .tabItem { Label(SidebarItem.rank.title, systemImage: SidebarItem.rank.icon) }
                .tag(SidebarItem.rank)
            PlayerView()
                .tabItem { Label(SidebarItem.player.title, systemImage: SidebarItem.player.icon) }
                .tag(SidebarItem.player)
            LibraryView()
                .tabItem { Label(SidebarItem.library.title, systemImage: SidebarItem.library.icon) }
                .tag(SidebarItem.library)
            MoreView()
                .tabItem { Label(SidebarItem.more.title, systemImage: SidebarItem.more.icon) }
                .tag(SidebarItem.more)
        }
        .tint(Color(red: 0.976, green: 0.259, blue: 0.322))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.current != nil {
                MiniPlayerBar(onTap: { tab = .player })
            }
        }
    }

    // MARK: iPad

    private var splitView: some View {
        NavigationSplitView {
            // 注意：List(data, selection:) 要求 selection 绑定元素的 ID 类型，
            // 这里用 ForEach + .tag 显式声明，才能绑 SidebarItem? 而不是 String?
            List(selection: $sidebar) {
                ForEach(SidebarItem.allCases) { item in
                    Label(item.title, systemImage: item.icon)
                        .tag(item)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
            .navigationTitle("free音乐盒")
        } detail: {
            detailContent
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if player.current != nil {
                        MiniPlayerBar(onTap: { sidebar = .player })
                    }
                }
        }
        .tint(Color(red: 0.976, green: 0.259, blue: 0.322))
    }

    @ViewBuilder
    private var detailContent: some View {
        switch sidebar ?? .search {
        case .search: SearchView()
        case .rank: RankingView()
        case .player: PlayerView()
        case .library: LibraryView()
        case .more: MoreView()
        }
    }
}
