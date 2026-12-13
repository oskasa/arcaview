import SwiftUI

@MainActor
final class ChannelViewModel: ObservableObject {
    let channel: Channel
    @Published var posts: [PostSummary] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?
    @Published var channelName: String?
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

    init(channel: Channel) {
        _vm = StateObject(wrappedValue: ChannelViewModel(channel: channel))
    }

    var body: some View {
        List {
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
        }
        .listStyle(.plain)
        .navigationTitle(vm.channelName ?? vm.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $vm.searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "채널 안에서 검색")
        .onSubmit(of: .search) { Task { await vm.reload() } }
        .onChange(of: vm.searchText) { text in
            if text.isEmpty { Task { await vm.reload() } }
        }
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
                    Toggle(isOn: Binding(
                        get: { vm.bestOnly },
                        set: { vm.bestOnly = $0; Task { await vm.reload() } }
                    )) { Label("개념글만", systemImage: "flame") }
                    Button { web = IdentifiedURL(Arca.writeURL(vm.channel.slug)) } label: {
                        Label("글쓰기", systemImage: "square.and.pencil")
                    }
                    Button { safari = IdentifiedURL(vm.url(page: 1)) } label: {
                        Label("Safari로 열기", systemImage: "safari")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $web) { WebSheet(url: $0.url, title: "글쓰기") }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.reload() } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }
}

struct PostRow: View {
    let post: PostSummary
    let showThumbnail: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                (categoryText + Text(post.title))
                    .font(.system(size: 15.5))
                    .lineLimit(3)
                if let extra = post.extra {
                    Text(extra).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                }
                HStack(spacing: 6) {
                    Text(post.author).lineLimit(1)
                    Text("·")
                    Text(Arca.relativeTime(post.date, fallback: post.timeText))
                    if !post.views.isEmpty { Label(post.views, systemImage: "eye").labelStyle(.compact) }
                    if !post.rate.isEmpty && post.rate != "0" { Label(post.rate, systemImage: "hand.thumbsup").labelStyle(.compact) }
                    if post.hasMedia && post.thumbnail == nil { Image(systemName: "photo") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if showThumbnail, let thumb = post.thumbnail {
                RemoteImage(url: thumb)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if post.commentCount > 0 {
                Text("\(post.commentCount)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.vertical, 3)
    }

    private var categoryText: Text {
        guard let c = post.category else { return Text("") }
        return Text("[\(c)] ").foregroundColor(.accentColor).font(.system(size: 14, weight: .semibold))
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
