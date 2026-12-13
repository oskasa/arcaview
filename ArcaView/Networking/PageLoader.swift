import UIKit
import WebKit

enum LoaderError: LocalizedError {
    case timeout
    case challenge(URL)
    case parse

    var errorDescription: String? {
        switch self {
        case .timeout: return "불러오는 데 너무 오래 걸렸어요."
        case .challenge: return "Cloudflare 인증이 필요해요."
        case .parse: return "페이지를 읽지 못했어요. (삭제됐거나, 로그인이 필요하거나, 사이트 구조가 바뀌었을 수 있어요)"
        }
    }
}

/// 아카라이브는 Cloudflare 뒤에 있어서 URLSession으로는 막혀요.
/// 그래서 화면에 안 보이는 WKWebView(진짜 Safari 엔진)로 페이지를 열고
/// DOM이 준비되면 HTML만 꺼내 와요. 쿠키(로그인, 인증)는 모든 웹뷰가 공유해요.
@MainActor
final class PageLoader {
    static let shared = PageLoader()

    private var rules: WKContentRuleList?
    private var rulesPrepared = false

    /// 이미지/영상/폰트/CSS 차단 규칙 (숨은 웹뷰용)
    func blockRules() async -> WKContentRuleList? {
        await prepareRules()
        return rules
    }

    func html(for url: URL) async throws -> String {
        await prepareRules()
        let session = LoadSession(url: url, rules: rules)
        return try await session.start()
    }

    /// HTML만 필요하니까 이미지/영상/폰트/CSS는 안 받아서 빠르게.
    private func prepareRules() async {
        guard !rulesPrepared else { return }
        rulesPrepared = true
        let json = #"[{"trigger":{"url-filter":".*","resource-type":["image","media","font","style-sheet"]},"action":{"type":"block"}}]"#
        rules = await withCheckedContinuation { (cont: CheckedContinuation<WKContentRuleList?, Never>) in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "arcaview-loader-block",
                encodedContentRuleList: json
            ) { list, _ in
                cont.resume(returning: list)
            }
        }
    }
}

@MainActor
private final class LoadSession: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private static let script = """
    (function(){
      var t = document.title || '';
      var real = document.querySelector('.vrow, .article-body, .board-article, .article-wrapper');
      var cf = t.indexOf('Just a moment') >= 0 || t.indexOf('잠시만') >= 0 ||
               (!real && document.querySelector('#challenge-form, #challenge-running, #challenge-stage, .cf-turnstile'));
      if (cf) { window.webkit.messageHandlers.loader.postMessage({cf: true}); return; }
      window.webkit.messageHandlers.loader.postMessage({html: '<!DOCTYPE html>' + document.documentElement.outerHTML});
    })();
    """

    private let url: URL
    private let webView: WKWebView
    private var continuation: CheckedContinuation<String, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var challengeTask: Task<Void, Never>?
    private var keepAlive: LoadSession?

    init(url: URL, rules: WKContentRuleList?) {
        self.url = url
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = Arca.applicationNameForUserAgent
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        if let rules { ucc.add(rules) }
        config.userContentController = ucc
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        super.init()
        ucc.add(WeakScriptHandler(self), name: "loader")
        webView.navigationDelegate = self
    }

    func start() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            continuation = cont
            keepAlive = self
            // 창에 붙어 있어야 JS 타이머(Cloudflare 검사)가 제대로 돌아가요.
            if let window = Self.hostWindow {
                webView.alpha = 0.01
                webView.isUserInteractionEnabled = false
                window.insertSubview(webView, at: 0)
            }
            webView.load(URLRequest(url: url))
            timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                self?.finish(.failure(LoaderError.timeout))
            }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        timeoutTask?.cancel()
        challengeTask?.cancel()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "loader")
        webView.removeFromSuperview()
        cont.resume(with: result)
        keepAlive = nil
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if body["cf"] != nil {
            // 보통 몇 초 안에 알아서 통과돼요. 안 되면 사용자가 직접 인증해야 해요.
            guard challengeTask == nil else { return }
            let url = self.url
            challengeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                if !Task.isCancelled { self?.finish(.failure(LoaderError.challenge(url))) }
            }
            return
        }
        if let html = body["html"] as? String {
            finish(.success(html))
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    private func handle(_ error: Error) {
        let ns = error as NSError
        // Cloudflare가 다른 주소로 넘길 때 생기는 취소는 무시
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        finish(.failure(error))
    }

    static var hostWindow: UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }
}

/// WKUserContentController가 핸들러를 강하게 붙잡아서 생기는 순환 참조 방지용.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}
