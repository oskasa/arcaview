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

    private static let fallbackMain: [ChannelLink] = [
        ("live", "베스트 라이브"), ("hotdeal", "핫딜"), ("headline", "개념글 모음"), ("breaking", "종합 속보"),
    ].map { ChannelLink(slug: $0.0, name: $0.1, icon: nil) }

    /// 사이트 구독 채널 + 앱 즐겨찾기 (겹치면 한 번만)
    private var myChannels: [ChannelLink] {
        var list = vm.data?.subscribed ?? []
        for f in store.favorites where !list.contains(where: { $0.slug == f.slug }) {
            list.append(ChannelLink(slug: f.slug, name: f.name, icon: nil))
        }
        return list
    }

    private var mainChannels: [ChannelLink] {
        let m = vm.data?.mainChannels ?? store.mainChannels
        return m.isEmpty ? Self.fallbackMain : m
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 주요 채널 칩
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mainChannels) { ch in
                            NavigationLink(value: Route.channel(ch.channel)) {
                                Text(ch.name)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.3))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 6)

                if store.loggedIn == false {
                    Button { showLogin = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.title2).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("로그인하기").font(.headline).foregroundStyle(.primary)
                                Text("구독 채널, 알림, 스크랩, 댓글 쓰기를 할 수 있어요")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }

                // 구독 채널 (동그란 아이콘 4줄 격자)
                if !myChannels.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(store.loggedIn == true ? "구독 채널" : "즐겨찾는 채널")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 16) {
                            ForEach(myChannels) { ch in
                                NavigationLink(value: Route.channel(ch.channel)) {
                                    VStack(spacing: 7) {
                                        RoundChannelIcon(name: ch.name, icon: ch.icon)
                                        Text(ch.name)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }

                // 채널별 최신글 카드
                if let boxes = vm.data?.boxes, !boxes.isEmpty {
                    Text("지금 뜨는 채널")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                    ForEach(boxes) { box in
                        BoxCard(box: box)
                    }
                }

                if vm.isLoading && vm.data == nil {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 40)
                }
                if let err = vm.error {
                    VStack(spacing: 8) {
                        Text("(｡•́︿•̀｡)").font(.title2)
                        Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("다시 시도") { Task { await vm.load(store: store) } }.buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
                }
            }
            .padding(.bottom, 30)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("아카뷰")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(value: Route.links(title: "알림", url: Arca.notificationURL)) {
                    Image(systemName: "bell.fill")
                }
            }
        }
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

struct RoundChannelIcon: View {
    let name: String
    let icon: URL?
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            if let icon {
                RemoteImage(url: icon)
            } else {
                LinearGradient(colors: [ChannelIcon.color(for: name), ChannelIcon.color(for: name).opacity(0.65)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// 채널 최신글 카드
struct BoxCard: View {
    let box: SummaryBox

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: Route.channel(box.channel.channel)) {
                HStack {
                    Text(box.channel.name).font(.headline)
                    Spacer()
                    Text("더보기").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider().padding(.horizontal, 14)
            ForEach(Array(box.posts.prefix(5))) { item in
                if let route = item.route {
                    NavigationLink(value: route) {
                        HStack(spacing: 6) {
                            Text(item.title).font(.subheadline).lineLimit(1)
                            if item.commentCount > 0 {
                                Text("[\(item.commentCount)]").font(.caption).foregroundStyle(Color.accentColor)
                            }
                            Spacer(minLength: 4)
                            Text(Arca.relativeTime(item.date, fallback: item.timeText))
                                .font(.caption2).foregroundStyle(.secondary).fixedSize()
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 2)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }
}

/// 알림 탭: 사이트의 /api/notification 을 그대로 읽어요
@MainActor
final class NotificationsViewModel: ObservableObject {
    @Published var items: [NotificationItem] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?

    func load() async {
        isLoading = true
        error = nil
        defer { isLoading = false; loaded = true }
        do {
            let html = try await PageLoader.shared.html(for: Arca.url("/api/notification"))
            items = try ArcaParser.parseNotifications(html: html)
        } catch LoaderError.challenge(let u) {
            challenge = IdentifiedURL(u)
        } catch {
            self.error = "알림을 못 불러왔어요. 로그인했는지 확인해 주세요."
        }
    }
}

struct NotificationsView: View {
    @StateObject private var vm = NotificationsViewModel()
    @State private var web: IdentifiedURL?

    var body: some View {
        List {
            ForEach(vm.items) { n in
                let content = HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(n.isRead ? Color.clear : Color.accentColor)
                        .frame(width: 8, height: 8)
                        .padding(.top, 7)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.title)
                            .font(.subheadline)
                            .foregroundStyle(n.isRead ? Color.secondary : Color.primary)
                            .lineLimit(3)
                        Text(Arca.relativeTime(n.date, fallback: ""))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let url = n.url, let route = Route(arcaURL: url) {
                    NavigationLink(value: route) { content }
                } else if let url = n.url {
                    Button { web = IdentifiedURL(url) } label: { content }.buttonStyle(.plain)
                } else {
                    content
                }
            }
            if vm.isLoading && vm.items.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
            }
            if vm.loaded && !vm.isLoading && vm.items.isEmpty {
                VStack(spacing: 10) {
                    if let err = vm.error {
                        Text("(=ↀωↀ=)").font(.title2)
                        Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("로그인") { web = IdentifiedURL(Arca.loginURL) }.buttonStyle(.borderedProminent)
                    } else {
                        Text("(˶ᵔ ᵕ ᵔ˶)").font(.title2)
                        Text("새 알림이 없어요").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationTitle("알림")
        .refreshable { await vm.load() }
        .task { if !vm.loaded { await vm.load() } }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { web = IdentifiedURL(Arca.notificationURL) } label: { Image(systemName: "globe") }
            }
        }
        .sheet(item: $web, onDismiss: { Task { await vm.load() } }) { WebSheet(url: $0.url, title: "알림") }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.load() } }) {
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
