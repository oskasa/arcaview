import SwiftUI

/// 아래 탭 4개: 홈 / 채널 / 알림 / 보관함
struct MainTabView: View {
    var body: some View {
        TabView {
            TabRoot { HomeView() }
                .tabItem { Label("홈", systemImage: "house.fill") }
            TabRoot { ChannelsView() }
                .tabItem { Label("채널", systemImage: "square.grid.2x2.fill") }
            TabRoot {
                LinkListView(title: "알림", url: Arca.notificationURL,
                             emptyText: "새 알림이 없어요", needsLogin: true)
            }
            .tabItem { Label("알림", systemImage: "bell.fill") }
            TabRoot { LibraryView() }
                .tabItem { Label("보관함", systemImage: "tray.full.fill") }
        }
    }
}

/// 탭마다 따로 쌓이는 화면 스택
struct TabRoot<Content: View>: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var router = Router()
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            content()
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .environmentObject(router)
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .channel(let ch):
            ChannelView(channel: ch)
        case .post(let ch, let id, let title):
            PostView(channel: ch, postID: id, initialTitle: title)
        case .links(let title, let url):
            LinkListView(title: title, url: url, emptyText: "아무것도 없어요", needsLogin: true)
        }
    }
}

/// 채널 탭: 내 즐겨찾기 + 사이트 주요 채널
struct ChannelsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @State private var showAdd = false

    private static let fallbackMain: [ChannelLink] = [
        ("live", "베스트 라이브"), ("hotdeal", "핫딜"), ("headline", "개념글 모음"),
        ("breaking", "종합 속보"), ("notice", "공지사항"),
    ].map { ChannelLink(slug: $0.0, name: $0.1, icon: nil) }

    var body: some View {
        List {
            Section {
                ForEach(store.favorites) { ch in
                    NavigationLink(value: Route.channel(ch)) { ChannelRow(name: ch.name, slug: ch.slug, icon: nil) }
                }
                .onDelete { store.favorites.remove(atOffsets: $0) }
                .onMove { store.favorites.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("즐겨찾기")
            } footer: {
                Text("채널 안에서 ☆ 를 눌러도 여기에 추가돼요.")
            }
            Section("주요 채널") {
                ForEach(store.mainChannels.isEmpty ? Self.fallbackMain : store.mainChannels) { ch in
                    NavigationLink(value: Route.channel(ch.channel)) { ChannelRow(name: ch.name, slug: ch.slug, icon: ch.icon) }
                }
            }
        }
        .navigationTitle("채널")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                EditButton()
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddChannelView().environmentObject(store).environmentObject(router)
        }
    }
}

struct ChannelRow: View {
    let name: String
    let slug: String
    let icon: URL?

    var body: some View {
        HStack(spacing: 12) {
            ChannelIcon(name: name, icon: icon, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body)
                Text("/b/\(slug)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ChannelIcon: View {
    let name: String
    let icon: URL?
    let size: CGFloat

    var body: some View {
        ZStack {
            if let icon {
                RemoteImage(url: icon)
            } else {
                LinearGradient(colors: [Self.color(for: name), Self.color(for: name).opacity(0.7)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }

    static func color(for name: String) -> Color {
        let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green, .red, .mint, .cyan]
        let h = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return palette[h % palette.count]
    }
}

struct AddChannelView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var name = ""

    private var slug: String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: s), url.host != nil, case .channel(let ch)? = Route(arcaURL: url) { return ch.slug }
        if let url = URL(string: s), url.host != nil, case .post(let ch, _, _)? = Route(arcaURL: url) { return ch }
        let cleaned = s.replacingOccurrences(of: "/b/", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return cleaned.isEmpty || cleaned.contains("/") || cleaned.contains(" ") ? nil : cleaned
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("채널 주소 또는 아이디 (예: hotdeal)", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("표시할 이름 (비우면 아이디)", text: $name)
                } footer: {
                    Text("arca.live/b/ 뒤에 오는 부분이 채널 아이디예요. 링크를 통째로 붙여넣어도 돼요.")
                }
                if let slug {
                    Section {
                        Button("바로 열어보기") {
                            dismiss()
                            router.path.append(Route.channel(Channel(slug: slug, name: name.isEmpty ? slug : name)))
                        }
                    }
                }
            }
            .navigationTitle("채널 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가") {
                        if let slug, !store.isFavorite(slug) {
                            store.favorites.append(Channel(slug: slug, name: name.isEmpty ? slug : name))
                        }
                        dismiss()
                    }
                    .disabled(slug == nil)
                }
            }
        }
    }
}
