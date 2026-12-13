import UIKit
import WebKit

/// 글 화면 뒤에 몰래 띄워두는 "진짜 아카라이브 글 페이지".
/// 추천·비추·스크랩·댓글 쓰기는 이 페이지의 진짜 버튼을 대신 눌러서 해요.
/// 그래서 사이트의 보안 토큰, 봇 검사, 로그인 상태를 그대로 써요.
@MainActor
final class LivePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let url: URL
    private var web: WKWebView?
    private var ready = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var alerts: [String] = []

    init(url: URL) {
        self.url = url
        super.init()
    }

    func start() async {
        guard web == nil else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = Arca.applicationNameForUserAgent
        if let rules = await PageLoader.shared.blockRules() {
            config.userContentController.add(rules)
        }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.alpha = 0.01
        web.isUserInteractionEnabled = false
        Self.hostWindow?.insertSubview(web, at: 0)
        self.web = web
        web.load(URLRequest(url: url))
    }

    func stop() {
        web?.stopLoading()
        web?.removeFromSuperview()
        web = nil
        ready = false
        resumeWaiters()
    }

    func reload() {
        ready = false
        web?.load(URLRequest(url: url))
    }

    // MARK: 동작

    struct VoteResult { let message: String?; let up: String?; let down: String? }

    func vote(up: Bool) async -> VoteResult {
        let id = up ? "rateUp" : "rateDown"
        let msg = await act("""
            var b = document.getElementById('\(id)');
            if (!b) return 'NOBTN';
            b.click(); return 'OK';
        """)
        let counts = await js("""
            return [ (document.getElementById('ratingUp')||{}).textContent || '',
                     (document.getElementById('ratingDown')||{}).textContent || '' ];
        """) as? [String]
        return VoteResult(message: msg,
                          up: counts?.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                          down: counts?.last?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    struct ScrapResult { let message: String?; let scrapped: Bool? }

    /// 스크랩 버튼 글자/모양으로 지금 스크랩된 상태인지 추측해요. 모르면 nil.
    func scrapState() async -> Bool? {
        let r = await js("""
            var b = document.querySelector('#scrapForm button, .scrap-btn');
            if (!b) return '';
            return (b.textContent || '') + '|' + b.className + '|' + (b.getAttribute('aria-pressed') || '');
        """) as? String
        return Self.parseScrapState(r)
    }

    static func parseScrapState(_ raw: String?) -> Bool? {
        guard let raw, !raw.isEmpty else { return nil }
        let t = raw.replacingOccurrences(of: " ", with: "")
        if t.contains("취소") || t.contains("스크랩됨") || t.contains("active") || t.contains("scraped") || t.contains("|true") {
            return true
        }
        return false
    }

    func scrap() async -> ScrapResult {
        let before = await scrapState()
        let msg = await act("""
            var b = document.querySelector('#scrapForm button, .scrap-btn');
            if (!b) return 'NOBTN';
            b.click(); return 'OK';
        """)
        let after = await scrapState()
        // 1) 사이트가 알려준 말이 있으면 그걸로 판단
        if let msg {
            if msg.contains("취소") || msg.contains("해제") { return ScrapResult(message: msg, scrapped: false) }
            if msg.contains("스크랩") && !msg.contains("못") { return ScrapResult(message: msg, scrapped: true) }
            return ScrapResult(message: msg, scrapped: after)
        }
        // 2) 버튼 상태가 바뀌었으면 그걸로
        if let after, after != before { return ScrapResult(message: nil, scrapped: after) }
        // 3) 모르면 이전 상태를 뒤집은 걸로
        return ScrapResult(message: nil, scrapped: before.map { !$0 })
    }

    /// 댓글/답글 쓰기. replyTo는 댓글 번호(c_ 뗀 것)
    func comment(_ text: String, replyTo: String?) async -> String? {
        let target = replyTo.map { ArticleTemplate.jsString($0) } ?? "null"
        let body = ArticleTemplate.jsString(text)
        return await act("""
            var target = \(target), text = \(body);
            var form = document.getElementById('commentForm');
            if (target) {
              var link = document.querySelector('.reply-link[data-target="' + target + '"]');
              if (link) {
                link.click();
                await new Promise(r => setTimeout(r, 600));
                var item = document.getElementById('c_' + target);
                var wrap = item && item.closest('.comment-wrapper');
                var f = wrap && wrap.querySelector('form.reply-form');
                if (!f) {
                  var all = Array.from(document.querySelectorAll('form.reply-form'));
                  f = all.filter(x => x.id !== 'commentForm').pop();
                }
                if (f) form = f;
              }
            }
            if (!form) return 'NOFORM';
            var ta = form.querySelector('textarea[name=content], textarea');
            if (!ta) return 'NOFORM';
            ta.focus();
            ta.value = text;
            ta.dispatchEvent(new Event('input', { bubbles: true }));
            ta.dispatchEvent(new Event('change', { bubbles: true }));
            var btn = form.querySelector('button[type=submit], #commentFormButton');
            if (btn) btn.click(); else form.requestSubmit ? form.requestSubmit() : form.submit();
            return 'OK';
        """, wait: 2.5)
    }

    /// 아카콘을 눌렀을 때 사이트가 보여주는 아카콘 상점 링크를 찾아봐요.
    func emoticonLink(id: String) async -> URL? {
        _ = await js("""
            var e = document.querySelector('.emoticon[data-id="\(id)"]');
            if (e) e.click();
            return 1;
        """)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        let href = await js("""
            var a = Array.from(document.querySelectorAll('a[href*="/e/"]'))
              .filter(x => !x.closest('nav, .navbar, footer, .dropdown-menu'));
            return a.length ? a[a.length - 1].href : '';
        """) as? String
        return href.flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    /// 사이트 스크립트가 다 뜬 뒤에 JS 실행 (알림 모두 읽기 등)
    func perform(_ body: String) async -> Any? {
        await js(body)
    }

    // MARK: 내부

    /// 동작 실행 → 잠깐 기다림 → 사이트가 띄운 안내(알림창/토스트/모달)를 모아서 돌려줘요.
    private func act(_ body: String, wait: Double = 1.6) async -> String? {
        await waitReady()
        alerts.removeAll()
        let r = await js(body) as? String
        if r == "NOBTN" || r == "NOFORM" {
            return "버튼을 찾지 못했어요. 로그인했는지 확인해 주세요."
        }
        try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        if let a = alerts.last { return a }
        let shown = await js("""
            var t = Array.from(document.querySelectorAll('.toast.show .toast-body, .toast .toast-body, .modal.show .modal-body, .alert:not(.d-none)'))
              .map(x => x.textContent.trim()).filter(x => x.length > 0 && x.length < 200);
            return t.length ? t[t.length - 1] : '';
        """) as? String
        return (shown?.isEmpty == false) ? shown : nil
    }

    private func js(_ body: String) async -> Any? {
        await waitReady()
        guard let web else { return nil }
        return try? await web.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .page)
    }

    private func waitReady() async {
        if ready || web == nil { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func resumeWaiters() {
        let w = waiters
        waiters.removeAll()
        w.forEach { $0.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let title = webView.title ?? ""
        if title.contains("Just a moment") || title.contains("잠시만") { return }
        ready = true
        resumeWaiters()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ready = true
        resumeWaiters()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ready = true
        resumeWaiters()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        alerts.append(message)
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        // 추천 취소 같은 확인 창은 "확인"으로
        alerts.append(message)
        completionHandler(true)
    }

    private static var hostWindow: UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }
}
