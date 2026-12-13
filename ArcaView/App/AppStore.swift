import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var favorites: [Channel] {
        didSet {
            if let data = try? JSONEncoder().encode(favorites) {
                UserDefaults.standard.set(data, forKey: "favorites")
            }
        }
    }
    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }
    @Published var showThumbnails: Bool {
        didSet { UserDefaults.standard.set(showThumbnails, forKey: "showThumbnails") }
    }

    /// 메인 페이지를 읽을 때마다 갱신돼요 (nil = 아직 모름)
    @Published var loggedIn: Bool?
    @Published var nickname: String?
    @Published var mainChannels: [ChannelLink] = []

    /// 최근 검색어 (최대 15개)
    @Published var recentSearches: [String] {
        didSet { UserDefaults.standard.set(recentSearches, forKey: "recentSearches") }
    }

    func addRecentSearch(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var list = recentSearches.filter { $0 != t }
        list.insert(t, at: 0)
        recentSearches = Array(list.prefix(15))
    }

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "favorites"),
           let list = try? JSONDecoder().decode([Channel].self, from: data) {
            favorites = list
        } else {
            favorites = Channel.defaults
        }
        let fs = d.double(forKey: "fontSize")
        fontSize = fs == 0 ? 16 : fs
        showThumbnails = d.object(forKey: "showThumbnails") as? Bool ?? true
        recentSearches = d.stringArray(forKey: "recentSearches") ?? []
    }

    func isFavorite(_ slug: String) -> Bool { favorites.contains { $0.slug == slug } }

    func toggleFavorite(_ channel: Channel) {
        if let i = favorites.firstIndex(where: { $0.slug == channel.slug }) {
            favorites.remove(at: i)
        } else {
            favorites.append(channel)
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var path = NavigationPath()

    /// arca.live 링크면 앱 안에서 열고 true.
    func open(_ url: URL) -> Bool {
        guard let route = Route(arcaURL: url) else { return false }
        path.append(route)
        return true
    }
}
