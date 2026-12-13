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
    /// 검색 기준: all, title_content, title, content, nickname, comment
    @Published var searchTarget = "all"
    /// 정렬: "", rating, rating72, ratingAll, commentCount, recentComment
    @Published var sort = ""
    /// 추천컷: "", 5, 10, 20, 30, 50, 70, 100
    @Published var cut = ""
    @Published var info: ChannelInfo?
    @Published var toast: String?
    @Published var notices: [PostSummary] = []

    private var page = 1
    private var reachedEnd = false
    private var generation = 0

    init(channel: Channel) { self.channel = channel }

    func url(page: Int) -> URL {
        var comps = URLComponents(url: Arca.channelURL(channel.slug), resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = []
        if bestOnly { items.append(URLQueryItem(name: "mode", value: "best")) }
        if let category { items.append(URLQueryItem(name: "category", value: category)) }
        if !sort.isEmpty { items.append(URLQueryItem(name: "sort", value: sort)) }
        if !cut.isEmpty { items.append(URLQueryItem(name: "cut", value: cut)) }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            items.append(URLQueryItem(name: "target", value: searchTarget))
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

    /// 구독 / 알림 버튼 (사이트 버튼 주소를 그대로 열어요)
    func toggle(_ which: String) async {
        let url = which == "subscribe" ? info?.subscribeURL : info?.notifyURL
        guard let url else { flash("로그인이 필요해요"); return }
        let before = which == "subscribe" ? info?.subscribed : info?.notified
        _ = try? await PageLoader.shared.html(for: url)
        await reload()
        let after = which == "subscribe" ? info?.subscribed : info?.notified
        if which == "subscribe" {
            flash(after == true ? "✅ 구독했어요" : (before == true ? "구독을 취소했어요" : "구독 상태를 확인해 주세요"))
        } else {
            flash(after == true ? "🔔 새 글 알림을 켰어요" : (before == true ? "알림을 껐어요" : "알림 상태를 확인해 주세요"))
        }
    }

    func flash(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == text { toast = nil }
        }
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
            if reset && !result.notices.isEmpty { notices = result.notices }
            if let i = result.info { info = i }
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
    @State private var showNotices = false
    @EnvironmentObject private var router: Router

    init(channel: Channel) {
        _vm = StateObject(wrappedValue: ChannelViewModel(channel: channel))
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let info = vm.info {
                    channelHeader(info)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                }
                if vm.categories.count > 1 {
                    categoryBar
                        .id("top")
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowSeparator(.hidden)
                } else {
                    Color.clear.frame(height: 1).id("top").listRowSeparator(.hidden)
                }
                if !vm.searchText.isEmpty || !vm.sort.isEmpty || !vm.cut.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundStyle(Color.accentColor)
                        Text(filterSummary).font(.subheadline).lineLimit(1)
                        Spacer()
                        Button("초기화") {
                            vm.searchText = ""; vm.sort = ""; vm.cut = ""; vm.searchTarget = "all"
                            Task { await vm.reload() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    .listRowSeparator(.hidden)
                }
                ForEach(vm.posts) { post in
                    NavigationLink(value: Route.post(channel: post.channel, id: post.id, title: post.title)) {
                        PostRow(post: post)
                    }
                    .contextMenu {
                        Button { router.path.append(Route.post(channel: post.channel, id: post.id, title: post.title)) } label: {
                            Label("글 열기", systemImage: "doc.text")
                        }
                        Button { UIPasteboard.general.string = Arca.postURL(post.channel, post.id).absoluteString } label: {
                            Label("링크 복사", systemImage: "link")
                        }
                    } preview: {
                        PostPreview(post: post, showImage: store.showThumbnails)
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
            .overlay(alignment: .top) {
                if let t = vm.toast {
                    Text(t)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 8)
                        .transition(.opacity)
                }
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
            SearchSheet(vm: vm)
                .environmentObject(store)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showNotices) {
            NoticeSheet(notices: vm.notices) { post in
                showNotices = false
                router.path.append(Route.post(channel: post.channel, id: post.id, title: post.title))
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.reload() } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }

    private var filterSummary: String {
        var parts: [String] = []
        if !vm.searchText.isEmpty { parts.append("\"\(vm.searchText)\" · \(SearchOptions.targetName(vm.searchTarget))") }
        if !vm.sort.isEmpty { parts.append(SearchOptions.sortName(vm.sort)) }
        if !vm.cut.isEmpty { parts.append("추천 \(vm.cut)개 이상") }
        return parts.joined(separator: " · ")
    }

    private func channelHeader(_ info: ChannelInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ChannelIcon(name: vm.channelName ?? vm.channel.name, icon: info.icon, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(vm.channelName ?? vm.channel.name).font(.headline)
                    if let stats = info.stats {
                        Text(stats).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            if let about = info.about {
                Text(about).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 8) {
                headerButton(info.subscribed ? "구독 중" : "구독", info.subscribed ? "checkmark" : "plus", on: info.subscribed) {
                    Task { await vm.toggle("subscribe") }
                }
                headerButton(info.notified ? "알림 중" : "알림", info.notified ? "bell.fill" : "bell", on: info.notified) {
                    Task { await vm.toggle("notify") }
                }
                if let wiki = info.wikiURL {
                    headerButton("채널 위키", "book.fill", on: false) { web = IdentifiedURL(wiki) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func headerButton(_ title: String, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(on ? Color.white : Color.accentColor)
                .background {
                    if on { Capsule().fill(Color.accentColor) }
                    else { Capsule().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1.2) }
                }
        }
        .buttonStyle(.plain)
    }

    private var categoryBar: some View {
        HStack(spacing: 0) {
            categoryChips
            Button { showSearch = true } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3)
                    .foregroundStyle(!vm.sort.isEmpty || !vm.cut.isEmpty ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 12)
            }
            .buttonStyle(.plain)
        }
    }

    private var categoryChips: some View {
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
            barButton("공지", "megaphone.fill", on: false) { showNotices = true }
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

enum SearchOptions {
    static let targets: [(String, String)] = [
        ("all", "전체"), ("title_content", "제목+내용"), ("title", "제목"),
        ("content", "내용"), ("nickname", "글쓴이"), ("comment", "댓글"),
    ]
    static let sorts: [(String, String)] = [
        ("", "최신순"), ("rating", "추천순 (24시간)"), ("rating72", "추천순 (3일)"),
        ("ratingAll", "추천순 (전체)"), ("commentCount", "댓글 많은 순 (3일)"), ("recentComment", "최근 댓글순"),
    ]
    static let cuts: [(String, String)] = [
        ("", "없음"), ("5", "5+"), ("10", "10+"), ("20", "20+"), ("30", "30+"), ("50", "50+"), ("70", "70+"), ("100", "100+"),
    ]
    static func targetName(_ v: String) -> String { targets.first { $0.0 == v }?.1 ?? "전체" }
    static func sortName(_ v: String) -> String { sorts.first { $0.0 == v }?.1 ?? "최신순" }
}

/// 검색: 검색어 + 기준 + 카테고리 + 개념글 + 정렬 + 최근 검색어
struct SearchSheet: View {
    @ObservedObject var vm: ChannelViewModel
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    @State private var text = ""
    @State private var target = "all"
    @State private var category: String?
    @State private var bestOnly = false
    @State private var sort = ""
    @State private var cut = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("\(vm.channelName ?? vm.channel.name)에서 검색", text: $text)
                            .focused($focused)
                            .submitLabel(.search)
                            .onSubmit(run)
                        if !text.isEmpty {
                            Button { text = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(focused ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1.5))

                    section("검색 기준") {
                        chips(SearchOptions.targets.map { ($0.0 as String?, $0.1) }, selected: target) { target = $0 ?? "all" }
                    }

                    if vm.categories.count > 1 {
                        section("카테고리") {
                            chips(vm.categories.map { ($0.value, $0.name) }, selected: category) { category = $0 }
                        }
                    }

                    section("보기") {
                        chips([("all", "전체글"), ("best", "개념글만")], selected: bestOnly ? "best" : "all") {
                            bestOnly = $0 == "best"
                        }
                    }

                    section("정렬") {
                        chips(SearchOptions.sorts.map { ($0.0 as String?, $0.1) }, selected: sort) { sort = $0 ?? "" }
                    }

                    section("추천컷") {
                        chips(SearchOptions.cuts.map { ($0.0 as String?, $0.1) }, selected: cut) { cut = $0 ?? "" }
                    }

                    if !store.recentSearches.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("최근 검색어").font(.subheadline.weight(.semibold))
                                Spacer()
                                Button("전체 삭제") { store.recentSearches = [] }
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(store.recentSearches, id: \.self) { q in
                                HStack {
                                    Button {
                                        text = q
                                        run()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tertiary)
                                            Text(q).foregroundStyle(.primary)
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        store.recentSearches.removeAll { $0 == q }
                                    } label: {
                                        Image(systemName: "xmark").font(.caption).foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 8)
                                Divider()
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("검색")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("검색", action: run).fontWeight(.bold) }
            }
            .onAppear {
                text = vm.searchText
                target = vm.searchTarget
                category = vm.category
                bestOnly = vm.bestOnly
                sort = vm.sort
                cut = vm.cut
                focused = vm.searchText.isEmpty
            }
        }
    }

    private func run() {
        store.addRecentSearch(text)
        vm.searchText = text
        vm.searchTarget = target
        vm.category = category
        vm.bestOnly = bestOnly
        vm.sort = sort
        vm.cut = cut
        dismiss()
        Task { await vm.reload() }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }

    private func chips(_ items: [(String?, String)], selected: String?, pick: @escaping (String?) -> Void) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.1) { item in
                let on = item.0 == selected
                Button { pick(item.0) } label: {
                    Text(item.1)
                        .font(.subheadline.weight(on ? .semibold : .regular))
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background {
                            if on {
                                Capsule().fill(Color.accentColor)
                            } else {
                                Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 칩을 줄바꿈하며 늘어놓는 간단한 레이아웃
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: width.isFinite ? width : maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

/// 채널 공지 목록
struct NoticeSheet: View {
    let notices: [PostSummary]
    let open: (PostSummary) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if notices.isEmpty {
                    Text("공지가 없어요").foregroundStyle(.secondary)
                }
                ForEach(notices) { n in
                    Button { open(n) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n.title).foregroundStyle(.primary).lineLimit(2)
                            Text("\(n.author) · \(Arca.relativeTime(n.date, fallback: n.timeText))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("공지")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
        }
    }
}

/// 목록에서 길게 눌렀을 때만 뜨는 미리보기 (사진 + 제목)
struct PostPreview: View {
    let post: PostSummary
    let showImage: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showImage, let thumb = post.thumbnail {
                RemoteImage(url: thumb)
                    .frame(width: 320, height: 260)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(post.title).font(.headline).lineLimit(3)
                HStack(spacing: 7) {
                    if let c = post.category { Text(c).foregroundStyle(Color.accentColor).fontWeight(.semibold) }
                    Text(post.author).lineLimit(1)
                    Text(Arca.relativeTime(post.date, fallback: post.timeText))
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
        }
        .frame(width: 320, alignment: .leading)
    }
}

struct PostRow: View {
    let post: PostSummary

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
