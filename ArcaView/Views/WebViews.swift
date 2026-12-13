import SwiftUI
import WebKit
import SafariServices

/// 진짜 아카라이브 웹페이지 (로그인, 글쓰기, 댓글, 추천, Cloudflare 인증).
/// 앱의 다른 웹뷰와 쿠키를 공유해서, 여기서 로그인하면 앱 전체가 로그인돼요.
struct WebSheet: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BrowserView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
        }
    }
}

struct BrowserView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = Arca.applicationNameForUserAgent
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

/// 짤 전체화면 보기. 웹뷰라서 움짤/webp도 움직이고 두 손가락으로 확대돼요.
struct ImageViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var toast: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ZoomMediaView(url: url)
                .ignoresSafeArea()
                .background(Color.black)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarBackground(Color.black.opacity(0.6), for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                    }
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        ShareLink(item: url)
                        Button {
                            Task { await save() }
                        } label: {
                            if saving { ProgressView() } else { Image(systemName: "square.and.arrow.down") }
                        }
                        .disabled(saving)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let toast {
                        Text(toast)
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 50)
                            .transition(.opacity)
                    }
                }
        }
    }

    private func save() async {
        saving = true
        do {
            try await PhotoSaver.save(from: url)
            withAnimation { toast = "저장했어요 ✨" }
        } catch {
            withAnimation { toast = "저장 실패: \(error.localizedDescription)" }
        }
        saving = false
        try? await Task.sleep(nanoseconds: 1_800_000_000)
        withAnimation { toast = nil }
    }
}

struct ZoomMediaView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        let src = ArticleTemplate.esc(url.absoluteString)
        let media = PhotoSaver.isVideo(url)
            ? "<video src=\"\(src)\" autoplay loop muted playsinline controls></video>"
            : "<img src=\"\(src)\">"
        let html = """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=8, user-scalable=yes">
        <style>html,body{margin:0;height:100%;background:#000}
        body{display:flex;align-items:center;justify-content:center}
        img,video{max-width:100vw;max-height:100vh;object-fit:contain}</style>
        </head><body>\(media)</body></html>
        """
        web.loadHTMLString(html, baseURL: Arca.base)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
