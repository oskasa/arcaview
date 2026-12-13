import SwiftUI

@MainActor
final class HomeViewModel: ObservableObject {
    @Published var data: HomeData?
    @Published var isLoading = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?

    func load(store: AppStore) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let html = try await PageLoader.shared.html(for: Arca.base)
            let d = try ArcaParser.parseHome(html: html)
            data = d
            store.loggedIn = d.loggedIn
            store.nickname = d.nickname
            if !d.mainChannels.isEmpty { store.mainChannels = d.mainChannels }
        } catch LoaderError.challenge(let u) {
            challenge = IdentifiedURL(u)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var vm = HomeViewModel()
    @State private var showLogin = false

    private static let shortcuts: [(slug: String, name: String, icon: String, color: Color)] = [
        ("live", "베스트 라이브", "flame.fill", .red),
        ("hotdeal", "핫딜", "tag.fill", .orange),
        ("headline", "개념글", "star.fill", .yellow),
        ("breaking", "속보", "bolt.fill", .blue),
    ]

    /// 사이트 구독 채널 + 앱 즐겨찾기 (겹치면 한 번만)
    private var quickChannels: [ChannelLink] {
        var list = vm.data?.subscribed ?? []
        for f in store.favorites where !list.contains(where: { $0.slug == f.slug }) {
            list.append(ChannelLink(slug: f.slug, name: f.name, icon: nil))
        }
        return list
    }

    var body: some View {
        List {
            // 로그인 안내
            if store.loggedIn == false {
                Section {
                    Button { showLogin = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.title2).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("로그인하기").font(.headline)
                                Text("구독 채널, 알림, 스크랩을 볼 수 있어요")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            // 빠른 이동
            Section {
                HStack(spacing: 0) {
                    ForEach(Self.shortcuts, id: \.slug) { s in
                        NavigationLink(value: Route.channel(Channel(slug: s.slug, name: s.name))) {
                            VStack(spacing: 6) {
                                Image(systemName: s.icon)
                                    .font(.title3)
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 46)
                                    .background(s.color.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Text(s.name).font(.caption).foregroundStyle(.primary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }

            // 구독 채널 / 즐겨찾기
            if !quickChannels.isEmpty {
                Section(store.loggedIn == true ? "구독 채널" : "즐겨찾기") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(quickChannels) { ch in
                                NavigationLink(value: Route.channel(ch.channel)) {
                                    VStack(spacing: 6) {
                                        ChannelIcon(name: ch.name, icon: ch.icon, size: 52)
                                        Text(ch.name)
                                            .font(.caption2)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .frame(width: 60)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }

            // 채널별 최신글 상자
            if let boxes = vm.data?.boxes {
                ForEach(boxes) { box in
                    Section {
                        ForEach(box.posts.prefix(5)) { item in
                            LinkRow(item: item, compact: true)
                        }
                    } header: {
                        NavigationLink(value: Route.channel(box.channel.channel)) {
                            HStack(spacing: 4) {
                                Text(box.channel.name).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                Spacer()
                            }
                        }
                        .textCase(nil)
                    }
                }
            }

            if vm.isLoading && vm.data == nil {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            if let err = vm.error {
                Section {
                    VStack(spacing: 8) {
                        Text("(｡•́︿•̀｡)").font(.title2)
                        Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("다시 시도") { Task { await vm.load(store: store) } }.buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(store.nickname.map { "\($0)님 안녕하세요" } ?? "아카뷰")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await vm.load(store: store) }
        .task { if vm.data == nil { await vm.load(store: store) } }
        .sheet(isPresented: $showLogin, onDismiss: { Task { await vm.load(store: store) } }) {
            WebSheet(url: Arca.loginURL, title: "로그인")
        }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.load(store: store) } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }
}

/// 링크 한 줄 (메인 상자, 알림, 스크랩, 최근 글 공용)
struct LinkRow: View {
    let item: LinkItem
    var compact = false
    @State private var safari: IdentifiedURL?

    var body: some View {
        Group {
            if let route = item.route {
                NavigationLink(value: route) { content }
            } else {
                Button { safari = IdentifiedURL(item.url) } label: { content }
                    .buttonStyle(.plain)
            }
        }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(compact ? .subheadline : .body)
                    .lineLimit(compact ? 1 : 3)
                if let d = item.detail, !d.isEmpty {
                    Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if item.commentCount > 0 {
                Text("\(item.commentCount)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }
            let t = Arca.relativeTime(item.date, fallback: item.timeText)
            if !t.isEmpty {
                Text(t).font(.caption2).foregroundStyle(.secondary).fixedSize()
            }
        }
    }
}

@MainActor
final class LinkListViewModel: ObservableObject {
    let url: URL
    @Published var items: [LinkItem] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?
    @Published var needsLogin = false

    init(url: URL) { self.url = url }

    func load() async {
        isLoading = true
        error = nil
        defer { isLoading = false; loaded = true }
        do {
            let html = try await PageLoader.shared.html(for: url)
            needsLogin = html.contains("/u/login") && !html.contains("/u/logout")
            items = try ArcaParser.parseLinks(html: html)
        } catch LoaderError.challenge(let u) {
            challenge = IdentifiedURL(u)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 알림 / 스크랩 / 최근 읽은 글
struct LinkListView: View {
    let title: String
    let emptyText: String
    let needsLoginHint: Bool
    @StateObject private var vm: LinkListViewModel
    @State private var web: IdentifiedURL?

    init(title: String, url: URL, emptyText: String, needsLogin: Bool) {
        self.title = title
        self.emptyText = emptyText
        self.needsLoginHint = needsLogin
        _vm = StateObject(wrappedValue: LinkListViewModel(url: url))
    }

    var body: some View {
        List {
            ForEach(vm.items) { LinkRow(item: $0) }
            if vm.isLoading && vm.items.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
            }
            if vm.loaded && !vm.isLoading && vm.items.isEmpty {
                VStack(spacing: 10) {
                    if needsLoginHint && vm.needsLogin {
                        Text("(=ↀωↀ=)").font(.title2)
                        Text("로그인이 필요해요").foregroundStyle(.secondary)
                        Button("로그인") { web = IdentifiedURL(Arca.loginURL) }.buttonStyle(.borderedProminent)
                    } else if let err = vm.error {
                        Text("(｡•́︿•̀｡)").font(.title2)
                        Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        Text("(˶ᵔ ᵕ ᵔ˶)").font(.title2)
                        Text(emptyText).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .refreshable { await vm.load() }
        .task { if !vm.loaded { await vm.load() } }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { web = IdentifiedURL(vm.url) } label: { Image(systemName: "globe") }
            }
        }
        .sheet(item: $web, onDismiss: { Task { await vm.load() } }) { WebSheet(url: $0.url, title: title) }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.load() } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }
}

/// 보관함 탭
struct LibraryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var web: IdentifiedURL?
    @State private var showSettings = false

    var body: some View {
        List {
            Section {
                if store.loggedIn == true, let nick = store.nickname {
                    Button {
                        web = IdentifiedURL(Arca.url("/u/@" + (nick.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nick)))
                    } label: {
                        HStack(spacing: 12) {
                            ChannelIcon(name: nick, icon: nil, size: 44)
                            VStack(alignment: .leading) {
                                Text(nick).font(.headline).foregroundStyle(.primary)
                                Text("내 프로필 보기").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Button { web = IdentifiedURL(Arca.loginURL) } label: {
                        Label("로그인", systemImage: "person.crop.circle")
                    }
                }
            }

            Section("보관함") {
                NavigationLink(value: Route.links(title: "스크랩", url: Arca.scrapURL)) {
                    Label("스크랩", systemImage: "bookmark.fill")
                }
                NavigationLink(value: Route.links(title: "최근 읽은 글", url: Arca.recentsURL)) {
                    Label("최근 읽은 글", systemImage: "clock.fill")
                }
                NavigationLink(value: Route.channel(Channel(slug: "my", name: "구독 채널 글"))) {
                    Label("구독 채널 글 모아보기", systemImage: "rectangle.stack.fill")
                }
            }

            Section("아카라이브") {
                webRow("아카콘 상점", "face.smiling", "/e/")
                webRow("포인트 내역", "p.circle", "/u/point_history")
                webRow("나의 신고 목록", "exclamationmark.bubble", "/u/reports")
                webRow("채널 만들기", "plus.square.on.square", "/u/create_private_board")
                webRow("사이트 설정", "slider.horizontal.3", "/settings")
            }

            Section {
                Button { showSettings = true } label: { Label("앱 설정", systemImage: "gearshape") }
            }
        }
        .navigationTitle("보관함")
        .sheet(item: $web) { WebSheet(url: $0.url, title: "아카라이브") }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }

    private func webRow(_ title: String, _ icon: String, _ path: String) -> some View {
        Button { web = IdentifiedURL(Arca.url(path)) } label: {
            HStack {
                Label(title, systemImage: icon).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}
