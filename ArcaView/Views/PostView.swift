import SwiftUI
import WebKit

@MainActor
final class PostViewModel: ObservableObject {
    let channel: String
    let postID: String
    @Published var detail: PostDetail?
    @Published var html: String?
    /// 나중에 불러온 댓글 전체 (본문을 다시 안 그리고 댓글 칸만 바꿔요)
    @Published var commentsHTML: String?
    @Published var isLoading = false
    @Published var error: String?
    @Published var challenge: IdentifiedURL?

    var url: URL { Arca.postURL(channel, postID) }

    init(channel: String, postID: String) {
        self.channel = channel
        self.postID = postID
    }

    func load(fontSize: Double) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let raw = try await PageLoader.shared.html(for: url)
            let d = try ArcaParser.parsePost(html: raw)
            detail = d
            let more = d.commentPages > 1
            commentsHTML = nil
            html = ArticleTemplate.render(d, fontSize: fontSize, loadingMore: more)
            isLoading = false
            if more { await loadAllComments(d) }
        } catch LoaderError.challenge(let u) {
            challenge = IdentifiedURL(u)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 아카라이브는 마지막 댓글 페이지만 주니까 나머지 페이지를 4개씩 나눠서 받아요.
    private func loadAllComments(_ d: PostDetail) async {
        let pages = Array(1...min(d.commentPages, 30))
        var byPage: [Int: [Comment]] = [d.commentPage: d.comments]
        let todo = pages.filter { $0 != d.commentPage }
        let base = url.absoluteString
        for start in stride(from: 0, to: todo.count, by: 4) {
            let chunk = Array(todo[start..<min(start + 4, todo.count)])
            await withTaskGroup(of: (Int, [Comment]?).self) { group in
                for p in chunk {
                    group.addTask { @MainActor in
                        guard let u = URL(string: "\(base)?cp=\(p)"),
                              let html = try? await PageLoader.shared.html(for: u) else { return (p, nil) }
                        return (p, try? ArcaParser.parseComments(html: html))
                    }
                }
                for await (p, list) in group {
                    if let list { byPage[p] = list }
                }
            }
        }
        var merged = d
        var seen = Set<String>()
        merged.comments = pages.flatMap { byPage[$0] ?? [] }.filter { seen.insert($0.id).inserted }
        guard detail?.title == d.title else { return }
        detail = merged
        commentsHTML = ArticleTemplate.commentsHTML(merged, loadingMore: false)
    }
}

struct PostView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var vm: PostViewModel
    let initialTitle: String?

    @State private var live: LivePage?
    @State private var controller = ArticleController()
    @State private var viewer: IdentifiedURL?
    @State private var web: IdentifiedURL?
    @State private var safari: IdentifiedURL?
    @State private var share: IdentifiedURL?
    @State private var compose: ComposeTarget?
    @State private var toast: String?
    @State private var busy = false
    @State private var scrapped: Bool?
    @State private var commentMenu: CommentMenuTarget?

    init(channel: String, postID: String, initialTitle: String?) {
        _vm = StateObject(wrappedValue: PostViewModel(channel: channel, postID: postID))
        self.initialTitle = initialTitle
    }

    var body: some View {
        sheets(lifecycle(chrome(content)))
    }

    private var commentMenuShown: Binding<Bool> {
        Binding(get: { commentMenu != nil }, set: { if !$0 { commentMenu = nil } })
    }

    private var commentMenuTitle: String {
        guard let m = commentMenu else { return "" }
        return m.author + "님의 댓글"
    }

    @ViewBuilder
    private func commentMenuButtons(_ m: CommentMenuTarget) -> some View {
        Button("답글 쓰기") { compose = ComposeTarget(replyTo: m.id, author: m.author) }
        if !m.text.isEmpty {
            Button("댓글 복사") { UIPasteboard.general.string = m.text; show("댓글을 복사했어요 📋") }
        }
        Button("댓글 링크 복사") {
            UIPasteboard.general.string = vm.url.absoluteString + "#c_" + m.id
            show("링크를 복사했어요 🔗")
        }
        Button("신고", role: .destructive) { web = IdentifiedURL(Arca.url("/reports/submit/comment/" + m.id)) }
    }

    private var content: some View {
        ZStack {
            if let html = vm.html {
                ArticleWebView(
                    html: html,
                    comments: vm.commentsHTML,
                    controller: controller,
                    onImage: { viewer = IdentifiedURL($0) },
                    onLink: openLink,
                    onAction: handle
                )
                .ignoresSafeArea(edges: .bottom)
            } else if let err = vm.error {
                VStack(spacing: 12) {
                    Text("(╥﹏╥)").font(.largeTitle)
                    Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    HStack {
                        Button("다시 시도") { Task { await vm.load(fontSize: store.fontSize) } }
                            .buttonStyle(.borderedProminent)
                        Button("웹으로 보기") { web = IdentifiedURL(vm.url) }
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            if vm.isLoading && vm.html == nil {
                ProgressView()
            }
        }
    }

    private func chrome<V: View>(_ base: V) -> some View {
        base
        .overlay(alignment: .bottomTrailing) {
            if vm.html != nil {
                Button { compose = ComposeTarget(replyTo: nil, author: nil) } label: {
                    Image(systemName: "ellipsis.bubble.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .background(Color.accentColor.gradient, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 18)
            }
        }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .navigationTitle(vm.detail?.title ?? initialTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { Task { await doScrap() } } label: {
                    Image(systemName: scrapped == true ? "bookmark.fill" : "bookmark")
                }
                ShareLink(item: vm.url) { Image(systemName: "square.and.arrow.up") }
                Menu {
                    Button { reloadAll() } label: { Label("새로고침", systemImage: "arrow.clockwise") }
                    Button { web = IdentifiedURL(vm.url) } label: { Label("웹으로 보기", systemImage: "globe") }
                    Button { safari = IdentifiedURL(vm.url) } label: { Label("Safari로 열기", systemImage: "safari") }
                    Button { UIPasteboard.general.url = vm.url; show("링크를 복사했어요 🔗") } label: {
                        Label("링크 복사", systemImage: "link")
                    }
                    Button(role: .destructive) { web = IdentifiedURL(Arca.url("/reports/submit/article/\(vm.postID)")) } label: {
                        Label("신고", systemImage: "exclamationmark.bubble")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }

    private func lifecycle<V: View>(_ base: V) -> some View {
        base
        .task {
            if vm.html == nil { await vm.load(fontSize: store.fontSize) }
        }
        .onAppear {
            if live == nil {
                let page = LivePage(url: vm.url)
                live = page
                Task {
                    await page.start()
                    let s = await page.scrapState()
                    scrapped = s
                    if s == true { markScrap(true) }
                }
            }
        }
        .onDisappear {
            live?.stop()
            live = nil
        }
        .onChange(of: store.fontSize) { size in
            if let d = vm.detail {
                vm.html = ArticleTemplate.render(d, fontSize: size)
                vm.commentsHTML = nil
            }
        }
    }

    private func sheets<V: View>(_ base: V) -> some View {
        base
        .fullScreenCover(item: $viewer) { ImageViewer(url: $0.url) }
        .sheet(item: $web, onDismiss: reloadAll) { WebSheet(url: $0.url, title: "아카라이브") }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(item: $share) { ActivityView(items: [$0.url]).presentationDetents([.medium, .large]) }
        .sheet(item: $compose) { target in
            ComposeSheet(target: target) { text in
                await sendComment(text, target: target)
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog(commentMenuTitle, isPresented: commentMenuShown,
                            titleVisibility: .visible, presenting: commentMenu) { m in
            commentMenuButtons(m)
        }
        .sheet(item: $vm.challenge, onDismiss: reloadAll) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }

    // MARK: 동작

    private func handle(_ action: [String: Any]) {
        guard let type = action["type"] as? String else { return }
        switch type {
        case "vote":
            let up = action["up"] as? Bool ?? true
            Task { await doVote(up: up) }
        case "scrap":
            Task { await doScrap() }
        case "share":
            share = IdentifiedURL(vm.url)
        case "report":
            web = IdentifiedURL(Arca.url("/reports/submit/article/\(vm.postID)"))
        case "reply":
            compose = ComposeTarget(replyTo: action["id"] as? String, author: action["author"] as? String)
        case "commentMenu":
            commentMenu = CommentMenuTarget(id: action["id"] as? String ?? "",
                                            author: action["author"] as? String ?? "",
                                            text: action["text"] as? String ?? "")
        case "emoticon":
            let id = action["id"] as? String ?? ""
            Task { await openEmoticon(id: id, src: action["src"] as? String) }
        default:
            break
        }
    }

    private func doVote(up: Bool) async {
        guard let live, !busy else { return }
        busy = true
        defer { busy = false }
        let r = await live.vote(up: up)
        if let u = r.up, !u.isEmpty {
            controller.run("document.getElementById('upCount').textContent = \(ArticleTemplate.jsString(u));")
        }
        if let d = r.down, !d.isEmpty {
            controller.run("document.getElementById('downCount').textContent = \(ArticleTemplate.jsString(d));")
        }
        show(r.message ?? (up ? "추천했어요 👍" : "비추천했어요 👎"))
    }

    private func doScrap() async {
        guard let live, !busy else { return }
        busy = true
        defer { busy = false }
        let r = await live.scrap()
        scrapped = r.scrapped
        markScrap(r.scrapped == true)
        switch r.scrapped {
        case .some(true): show("🔖 스크랩했어요")
        case .some(false): show("스크랩을 취소했어요")
        case .none: show(r.message ?? "스크랩 버튼을 눌렀어요 (결과는 보관함에서 확인해 주세요)")
        }
    }

    private func markScrap(_ on: Bool) {
        controller.run("""
            var b = document.getElementById('scrapBtn');
            if (b) { b.classList.toggle('on', \(on)); b.textContent = \(on) ? '🔖 스크랩됨' : '🔖 스크랩'; }
        """)
    }

    private func sendComment(_ text: String, target: ComposeTarget) async -> Bool {
        guard let live else { return false }
        let msg = await live.comment(text, replyTo: target.replyTo)
        if let msg, msg.contains("못") || msg.contains("로그인") || msg.contains("오류") || msg.contains("실패") {
            show(msg)
            return false
        }
        show(msg ?? "댓글을 남겼어요 💬")
        reloadAll()
        return true
    }

    private func openEmoticon(id: String, src: String?) async {
        if !id.isEmpty, let live, let url = await live.emoticonLink(id: id) {
            web = IdentifiedURL(url)
            return
        }
        // 상점 링크를 못 찾으면 아카콘 크게 보기
        if let src, let url = URL(string: src) { viewer = IdentifiedURL(url) }
    }

    private func openLink(_ url: URL) {
        if !router.open(url) {
            if url.scheme == "http" || url.scheme == "https" {
                safari = IdentifiedURL(url)
            } else {
                UIApplication.shared.open(url)
            }
        }
    }

    private func reloadAll() {
        Task { await vm.load(fontSize: store.fontSize) }
        live?.reload()
    }

    private func show(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { toast = text }
        let current = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == current { withAnimation { toast = nil } }
        }
    }
}

struct CommentMenuTarget: Identifiable {
    let id: String
    let author: String
    let text: String
}

struct ComposeTarget: Identifiable {
    let replyTo: String?
    let author: String?
    var id: String { replyTo ?? "new" }
}

/// 댓글 / 답글 쓰기 창
struct ComposeSheet: View {
    let target: ComposeTarget
    let send: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                if let author = target.author {
                    Label("\(author)님에게 답글", systemImage: "arrowshape.turn.up.left.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                }
                TextEditor(text: $text)
                    .focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                Text("아카콘·음성 댓글은 글 메뉴의 \"웹으로 보기\"에서 쓸 수 있어요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(target.replyTo == nil ? "댓글 쓰기" : "답글 쓰기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("등록") {
                            sending = true
                            Task {
                                let ok = await send(text)
                                sending = false
                                if ok { dismiss() }
                            }
                        }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .onAppear { focused = true }
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// 글 웹뷰에 JS를 보낼 수 있게 붙잡아 두는 작은 리모컨
final class ArticleController {
    weak var webView: WKWebView?
    func run(_ js: String) { webView?.evaluateJavaScript(js, completionHandler: nil) }
}

/// 본문 + 댓글을 한 장의 HTML로 보여줘요.
struct ArticleWebView: UIViewRepresentable {
    let html: String
    let comments: String?
    let controller: ArticleController
    let onImage: (URL) -> Void
    let onLink: (URL) -> Void
    let onAction: ([String: Any]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = Arca.applicationNameForUserAgent
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(WeakScriptHandler(context.coordinator), name: "image")
        config.userContentController.add(WeakScriptHandler(context.coordinator), name: "action")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.backgroundColor = .systemBackground
        web.allowsLinkPreview = false
        controller.webView = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        controller.webView = web
        if c.loadedHTML != html {
            c.loadedHTML = html
            c.finished = false
            c.appliedComments = nil
            web.loadHTMLString(html, baseURL: Arca.base)
        }
        c.applyComments(web)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ArticleWebView
        var loadedHTML: String?
        var finished = false
        var appliedComments: String?

        init(_ parent: ArticleWebView) { self.parent = parent }

        func applyComments(_ web: WKWebView) {
            guard finished, let comments = parent.comments, comments != appliedComments else { return }
            appliedComments = comments
            web.evaluateJavaScript("document.getElementById('comments').innerHTML = \(ArticleTemplate.jsString(comments));",
                                   completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finished = true
            applyComments(webView)
        }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "action", let body = message.body as? [String: Any] {
                parent.onAction(body)
            } else if let s = message.body as? String, let url = Arca.resolve(s) {
                parent.onImage(url)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                decisionHandler(.cancel)
                if url.fragment != nil, url.path == "/" || url.path.isEmpty { return }
                parent.onLink(url)
                return
            }
            decisionHandler(.allow)
        }
    }
}
