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

    @State private var viewer: IdentifiedURL?
    @State private var web: IdentifiedURL?
    @State private var safari: IdentifiedURL?

    init(channel: String, postID: String, initialTitle: String?) {
        _vm = StateObject(wrappedValue: PostViewModel(channel: channel, postID: postID))
        self.initialTitle = initialTitle
    }

    var body: some View {
        ZStack {
            if let html = vm.html {
                ArticleWebView(
                    html: html,
                    comments: vm.commentsHTML,
                    onImage: { viewer = IdentifiedURL($0) },
                    onLink: { url in
                        if !router.open(url) {
                            if url.scheme == "http" || url.scheme == "https" {
                                safari = IdentifiedURL(url)
                            } else {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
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
        .navigationTitle(vm.detail?.title ?? initialTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { web = IdentifiedURL(vm.url.appendingFragment("comment")) } label: {
                    Image(systemName: "text.bubble")
                }
                Menu {
                    Button { Task { await vm.load(fontSize: store.fontSize) } } label: {
                        Label("새로고침", systemImage: "arrow.clockwise")
                    }
                    Button { web = IdentifiedURL(vm.url) } label: {
                        Label("웹으로 보기 (추천·댓글 쓰기)", systemImage: "globe")
                    }
                    Button { safari = IdentifiedURL(vm.url) } label: {
                        Label("Safari로 열기", systemImage: "safari")
                    }
                    Button { UIPasteboard.general.url = vm.url } label: {
                        Label("링크 복사", systemImage: "link")
                    }
                    ShareLink(item: vm.url) { Label("공유", systemImage: "square.and.arrow.up") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { if vm.html == nil { await vm.load(fontSize: store.fontSize) } }
        .onChange(of: store.fontSize) { size in
            if let d = vm.detail {
                vm.html = ArticleTemplate.render(d, fontSize: size)
                vm.commentsHTML = nil
            }
        }
        .fullScreenCover(item: $viewer) { ImageViewer(url: $0.url) }
        .sheet(item: $web, onDismiss: { Task { await vm.load(fontSize: store.fontSize) } }) {
            WebSheet(url: $0.url, title: "웹")
        }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(item: $vm.challenge, onDismiss: { Task { await vm.load(fontSize: store.fontSize) } }) {
            WebSheet(url: $0.url, title: "인증하고 닫아주세요")
        }
    }
}

private extension URL {
    func appendingFragment(_ f: String) -> URL {
        var c = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        c.fragment = f
        return c.url ?? self
    }
}

/// 본문 + 댓글을 한 장의 HTML로 보여줘요.
struct ArticleWebView: UIViewRepresentable {
    let html: String
    let comments: String?
    let onImage: (URL) -> Void
    let onLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = Arca.applicationNameForUserAgent
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(WeakScriptHandler(context.coordinator), name: "image")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.backgroundColor = .systemBackground
        web.allowsLinkPreview = false
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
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
            web.evaluateJavaScript("document.getElementById('comments').innerHTML = \(ArticleTemplate.jsString(comments));")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finished = true
            applyComments(webView)
        }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if let s = message.body as? String, let url = Arca.resolve(s) {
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
