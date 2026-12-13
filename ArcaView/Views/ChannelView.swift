import SwiftUI

@MainActor
final class ChannelViewModel: ObservableObject {
    let channel: Channel
    @Published var posts: [PostSummary] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?
    @Published var channelName: String?
    @Published var categories: [ChannelCategory] = []
    @Published var category: String?
    @Published var bestOnly = false
    @Published var searchText = ""

    private var page = 1
    private var reachedEnd = false
    private var generation = 0

    init(channel: Channel) { self.channel = channel }

    func url(page: Int) -> URL {
        var comps = URLComponents(url: Arca.channelURL(channel.slug), resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = []
        if bestOnly { items.append(URLQueryItem(name: "mode", value: "best")) }
        if let category { items.append(URLQueryItem(name: "category", value: category)) }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            items.append(URLQueryItem(name: "target", value: "all"))
            items.append(URLQueryItem(name: "keyword", value: q))
        }
        if page > 1 { items.append(URLQueryItem(name: "p", value: String(page))) }
        comps.queryItems = items.isEmpty ? nil : items
        return comps.url!
    }

    func reload() async {
        generation += 1
        page = 1
        reachedEnd = false
        await load(page: 1, reset: true)
    }

    func loadMore() async {
        guard !isLoading, !reachedEnd, error == nil else { return }
        await load(page: page + 1, reset: false)
    }

    /// 카테고리 탭을 옆으로 넘기기 (+1 오른쪽, -1 왼쪽)
    func shiftCategory(_ delta: Int) {
        guard !categories.isEmpty else { return }
        let idx = categories.firstIndex(where: { $0.value == category }) ?? 0
        let next = idx + delta
        guard categories.indices.contains(next) else { return }
        category = categories[next].value
        Task { await reload() }
    }

    private func load(page target: Int, reset: Bool) async {
        let gen = generation
        isLoading = true
        error = nil
        defer { if gen == generation { isLoading = false } }
        do {
            let html = try await PageLoader.shared.html(for: url(page: target))
            let result = try ArcaParser.parseList(html: html, channel: channel.slug)
            guard gen == generation else { return }
            if reset { posts = [] }
            let seen = Set(posts.map(\.id))
            let fresh = result.posts.filter { !seen.contains($0.id) }
            if result.posts.isEmpty { reachedEnd = true }
            posts += fresh
            page = target
            if let n = result.channelName { channelName = n }
            if !result.categories.isEmpty && (categories.isEmpty || category == nil) {
                categories = result.categories
            }
        } catch LoaderError.challenge(let u) {
            challenge = IdentifiedURL(u)
        } catch {
            if gen == generation { self.error = error.localizedDescription }
        }
    }
}

struct ChannelView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var vm: ChannelViewModel
    @State private var web: IdentifiedURL?
    @State private var safari: IdentifiedURL?
    @State private var showSearch = false

    init(channel: Channel) {
        _vm = StateObject(wrappedValue: ChannelViewModel(channel: channel))
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if vm.categories.count > 1 {
                    categoryBar
                        .id("top")
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowSeparator(.hidden)
                } else {
                    Color.clear.frame(height: 1).id("top").listRowSeparator(.hidden)
                }
                if !vm.searchText.isEmpty {
                    HStack {
                        Label("\"\(vm.searchText)\" 검색 결과", systemImage: "magnifyingglass")
                            .font(.subheadline)
                        Spacer()
                        Button("지우기") { vm.searchText = ""; Task { await vm.reload() } }
                            .font(.subheadline)
                    }
                    .listRowSeparator(.hidden)
                }
                ForEach(vm.posts) { post in
                    NavigationLink(value: Route.post(channel: post.channel, id: post.id, title: post.title)) {
                        PostRow(post: post, showThumbnail: store.showThumbnails)
                    }
                    .onAppear {
                        if post.id == vm.posts.last?.id { Task { await vm.loadMore() } }
                    }
                }
                if vm.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                }
                if let err = vm.error {
                    VStack(spacing: 10) {
                        Text("(｡•́︿•̀｡)").font(.title2)
                        Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("다시 시도") {
                            vm.error = nil
                            Task {
                                if vm.posts.isEmpty { await vm.reload() } else { await vm.loadMore() }
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .listRowSeparator(.hidden)
                }
                if !vm.isLoading && vm.error == nil && vm.posts.isEmpty {
                    Text("글이 없어요").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
                Color.clear.frame(height: 70).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            // 옆으로 밀어서 카테고리 넘기기
            .simultaneousGesture(
                DragGesture(minimumDistance: 40)
                    .onEnded { v in
                        let dx = v.translation.width, dy = v.translation.height
                        guard abs(dx) > 90, abs(dx) > abs(dy) * 2, v.startLocation.x > 40 else { return }
                        withAnimation { vm.shiftCategory(dx < 0 ? 1 : -1) }
                    }
            )
            .overlay(alignment: .bottom) {
                floatingBar(proxy: proxy)
            }
        }
        .navigationTitle(vm.channelName ?? vm.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await vm.reload() }
        .task { if vm.posts.isEmpty { await vm.reload() } }
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    store.toggleFavorite(Channel(slug: vm.channel.slug, name: vm.channelName ?? vm.channel.name))
                } label: {
                    Image(systemName: store.isFavorite(vm.channel.slug) ? "star.fill" : "star")
                }
                Menu {
                    Button { safari = IdentifiedURL(vm.url(page: 1)) } label: {
                        Label("Safari로 열기", systemImage: "safari")
                    }
                    Button { web = IdentifiedURL(Arca.channelURL(vm.channel.slug)) } label: {
                        Label("웹으로 보기", systemImage: "globe")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $web, onDismiss: { Task { await vm.reload() } }) { WebSheet(url: $0.url, title: vm.channelName ?? "아카라이브") }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(isPresented: $showSearch) {
            SearchSheet(text: vm.searchText) { q in
                vm.searchText = q
                Task { await vm.reload() }
            }
            .presentationDetents([.height(220)])
        }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.reload() } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }

    private var categoryBar: some View {
        ScrollViewReader { p in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.categories) { c in
                        let on = c.value == vm.category
                        Button {
                            vm.category = c.value
                            Task { await vm.reload() }
                        } label: {
                            Text(c.name)
                                .font(.subheadline.weight(on ? .bold : .regular))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .foregroundStyle(on ? Color.white : Color.accentColor)
                                .background {
                                    if on {
                                        Capsule().fill(Color.accentColor)
                                    } else {
                                        Capsule().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1.2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(c.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .onChange(of: vm.category) { v in
                withAnimation { p.scrollTo(v ?? "", anchor: .center) }
            }
        }
    }

    private func floatingBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            barButton("전체", "house.fill", on: !vm.bestOnly) {
                if vm.bestOnly || vm.category != nil || !vm.searchText.isEmpty {
                    vm.bestOnly = false
                    vm.category = nil
                    vm.searchText = ""
                    Task { await vm.reload() }
                } else {
                    withAnimation { proxy.scrollTo("top", anchor: .top) }
                }
            }
            barButton("개념글", "star.fill", on: vm.bestOnly) {
                vm.bestOnly.toggle()
                Task { await vm.reload() }
            }
            barButton("검색", "magnifyingglass", on: !vm.searchText.isEmpty) { showSearch = true }
            barButton("글쓰기", "square.and.pencil", on: false) {
                web = IdentifiedURL(Arca.writeURL(vm.channel.slug))
            }
        }
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private func barButton(_ title: String, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                Text(title).font(.caption2)
            }
            .foregroundStyle(on ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

struct SearchSheet: View {
    @State var text: String
    let onSearch: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextField("채널 안에서 검색", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { onSearch(text); dismiss() }
                Button {
                    onSearch(text); dismiss()
                } label: {
                    Label("검색", systemImage: "magnifyingglass").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("검색")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { focused = true }
        }
    }
}

struct PostRow: View {
    let post: PostSummary
    let showThumbnail: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if post.isBest {
                        Image(systemName: "star.fill").foregroundStyle(.yellow).font(.subheadline)
                    } else if post.hasMedia {
                        Image(systemName: "photo").foregroundStyle(.secondary).font(.subheadline)
                    }
                    (Text(post.title)
                        + (post.commentCount > 0
                           ? Text("  [\(post.commentCount)]").foregroundColor(.accentColor).font(.system(size: 14))
                           : Text("")))
                        .font(.system(size: 15.5))
                        .lineLimit(2)
                }
                if let extra = post.extra {
                    Text(extra).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                }
                HStack(spacing: 7) {
                    if let c = post.category {
                        Text(c).foregroundStyle(Color.accentColor).fontWeight(.semibold)
                    }
                    Text(post.author).lineLimit(1)
                    Text(Arca.relativeTime(post.date, fallback: post.timeText))
                    if !post.views.isEmpty { Label(post.views, systemImage: "eye").labelStyle(.compact) }
                    if !post.rate.isEmpty { Label(post.rate, systemImage: "hand.thumbsup").labelStyle(.compact) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if showThumbnail, let thumb = post.thumbnail {
                RemoteImage(url: thumb)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.vertical, 3)
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) { configuration.icon.imageScale(.small); configuration.title }
    }
}

extension LabelStyle where Self == CompactLabelStyle {
    static var compact: CompactLabelStyle { CompactLabelStyle() }
}
