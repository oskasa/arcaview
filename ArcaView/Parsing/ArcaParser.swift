import Foundation
import SwiftSoup

/// 아카라이브 웹페이지 HTML → 앱 데이터.
/// 사이트 구조가 바뀌면 여기만 고치면 돼요.
enum ArcaParser {

    // MARK: - 글 목록

    static func parseList(html: String, channel: String) throws -> ChannelPage {
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        var posts: [PostSummary] = []
        var notices: [PostSummary] = []

        for row in try doc.select(".list-table .vrow, .article-list .vrow") {
            if row.hasClass("head") || row.hasClass("notice-service") { continue }
            let isNotice = row.hasClass("notice")

            // 링크: 일반 채널은 a.vrow 자체, 핫딜 같은 하이브리드 목록은 안쪽 a.title
            var href = row.tagName() == "a" ? try row.attr("href") : ""
            if href.isEmpty, let a = try row.select("a.title").first() { href = try a.attr("href") }
            guard let ref = postRef(href) else { continue }

            let commentCount = Int((try row.select(".comment-count").first()?.text() ?? "").filter(\.isNumber)) ?? 0
            let category = try row.select(".col-title .badge, .vrow-top .badge").first()?.text()
            let hasMedia = try !row.select(".media-icon").isEmpty()

            let titleEl = try row.select(".col-title .title").first()
                ?? row.select("a.title.hybrid-title").first()
                ?? row.select(".col-title").first()
            var title = ""
            if let titleEl {
                _ = try titleEl.select(".comment-count, .info, .badge, .badges, .media-icon").remove()
                title = try titleEl.text()
            }
            title = title.replacingOccurrences(of: #"\s*\[\d+\]\s*$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            let timeEl = try row.select("time[datetime]").first()
            let date = parseDate(try timeEl?.attr("datetime") ?? "")

            var thumb: URL?
            if let img = try row.select(".vrow-preview img").first() {
                let src = try img.attr("src")
                thumb = Arca.resolve(src.isEmpty ? try img.attr("data-src") : src)
            }

            // 핫딜 채널 가격/배송비 같은 덤 정보
            var extra: String?
            if let price = try row.select(".deal-price").first()?.text(), !price.isEmpty {
                let delivery = try row.select(".deal-delivery").first()?.text() ?? ""
                extra = delivery.isEmpty ? price : "\(price) · 배송 \(delivery)"
            }

            let summary = (PostSummary(
                id: ref.id,
                channel: ref.channel,
                title: title,
                category: category?.isEmpty == true ? nil : category,
                author: try userName(in: row.select(".col-author").first()),
                date: date,
                timeText: try timeEl?.text() ?? "",
                views: try row.select(".col-view").first()?.text() ?? "",
                rate: try row.select(".col-rate").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                commentCount: commentCount,
                thumbnail: thumb,
                hasMedia: hasMedia,
                extra: extra,
                isBest: try !row.select("[class*=star]").isEmpty()
            ))
            if isNotice { notices.append(summary) } else { posts.append(summary) }
        }

        var name = try doc.select(".board-title .title").first()?.attr("data-channel-name") ?? ""
        if name.isEmpty { name = try doc.select(".board-title .title").first()?.text() ?? "" }
        if name.isEmpty {
            name = (try doc.title()).components(separatedBy: " - ").first ?? ""
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)

        var categories: [ChannelCategory] = []
        for a in try doc.select(".board-category .item a") {
            let label = try a.text().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let href = try a.attr("href")
            let value = URLComponents(string: href)?.queryItems?.first(where: { $0.name == "category" })?.value
            if !categories.contains(where: { $0.value == value }) {
                categories.append(ChannelCategory(name: label, value: value))
            }
        }
        var info: ChannelInfo?
        if let bt = try doc.select(".board-title").first() {
            func link(_ sel: String) throws -> (URL?, Bool) {
                guard let a = try bt.select(sel).first() else { return (nil, false) }
                return (Arca.resolve(try a.attr("href")), a.hasClass("active"))
            }
            let sub = try link("a.subscribe-btn")
            let noti = try link("a.notificate-btn")
            let lines = try bt.select(".description > div").array().map { try $0.text() }.filter { !$0.isEmpty }
            var wiki: URL?
            for a in try bt.select(".buttons a[href]") {
                if try a.text().contains("위키") { wiki = Arca.resolve(try a.attr("href")) }
            }
            var icon: URL?
            if let img = try bt.select("img.channel-icon").first() { icon = Arca.resolve(try img.attr("src")) }
            info = ChannelInfo(icon: icon, wikiURL: wiki, subscribeURL: sub.0, subscribed: sub.1,
                               notifyURL: noti.0, notified: noti.1,
                               stats: lines.first, about: lines.count > 1 ? lines[1] : nil)
        }

        return ChannelPage(posts: posts, notices: notices, info: info,
                           channelName: name.isEmpty ? nil : cleanChannelName(name), categories: categories)
    }

    // MARK: - 글 본문 + 댓글

    static func parsePost(html: String) throws -> PostDetail {
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        let head = try doc.select(".article-head").first()

        var category: String?
        var title = ""
        if let titleEl = try head?.select(".title").first() {
            category = try titleEl.select(".badge").first()?.text()
            _ = try titleEl.select(".badge").remove()
            title = try titleEl.text()
        }

        guard let content = try doc.select(".article-body .article-content").first()
                ?? doc.select(".article-content").first() else {
            throw LoaderError.parse
        }
        _ = try content.select("script, noscript, style").remove()
        // 지연 로딩 이미지 정리
        for img in try content.select("img[data-src]") {
            if try img.attr("src").isEmpty { try img.attr("src", try img.attr("data-src")) }
        }
        let bodyHTML = try content.html()

        func info(_ label: String) throws -> String? {
            for h in try doc.select(".article-info .head") {
                if try h.text().trimmingCharacters(in: .whitespaces) == label {
                    return try h.nextElementSibling()?.text()
                }
            }
            return nil
        }

        let dateRaw = try head?.select("time[datetime]").first()?.attr("datetime")
            ?? doc.select(".article-info time[datetime]").first()?.attr("datetime")
            ?? ""

        var commentPages = 1
        var commentPage = 1
        for a in try doc.select(".article-comment .pagination .page-link") {
            if let n = Int(try a.text().trimmingCharacters(in: .whitespaces)) { commentPages = max(commentPages, n) }
        }
        if let active = try doc.select(".article-comment .pagination .active").first(),
           let n = Int(try active.text().trimmingCharacters(in: .whitespaces)) {
            commentPage = n
        } else {
            commentPage = commentPages
        }

        var authorAvatar: URL?
        if let img = try head?.select(".member-info .avatar img").first() {
            authorAvatar = Arca.resolve(try img.attr("src"))
        }

        return PostDetail(
            title: title.isEmpty ? (try doc.title()) : title,
            category: category,
            author: try userName(in: head?.select(".member-info").first()),
            authorAvatar: authorAvatar,
            date: parseDate(dateRaw),
            views: try info("조회수"),
            rate: try info("추천"),
            rateDown: try info("비추천"),
            commentCount: try info("댓글"),
            bodyHTML: bodyHTML,
            comments: try parseComments(doc),
            commentPages: commentPages,
            commentPage: commentPage
        )
    }

    /// 댓글 다른 페이지만 따로 읽을 때
    static func parseComments(html: String) throws -> [Comment] {
        try parseComments(SwiftSoup.parse(html, "https://arca.live"))
    }

    static func parseComments(_ doc: Document) throws -> [Comment] {
        var result: [Comment] = []
        for item in try doc.select(".article-comment .list-area .comment-item") {
            let depth = max(0, try item.parents().filter { $0.hasClass("comment-wrapper") }.count - 1)
            let infoRow = try item.select(".info-row").first()
            let pre = try item.select(".message .text pre").first() ?? item.select(".text pre").first()
            let text = try pre.map(preText) ?? ""

            var emoticons: [Emoticon] = []
            for emo in try item.select(".message .emoticon") {
                var src = try emo.attr("src")
                if src.isEmpty { src = try emo.attr("data-src") }
                if emo.tagName() == "video" {
                    let poster = try emo.attr("poster")
                    if !poster.isEmpty { src = poster }
                }
                let eid = try emo.attr("data-id")
                if let u = Arca.resolve(src) { emoticons.append(Emoticon(url: u, id: eid.isEmpty ? nil : eid)) }
            }
            var avatar: URL?
            if let img = try infoRow?.select(".avatar img").first() {
                avatar = Arca.resolve(try img.attr("src"))
            }

            if text.isEmpty && emoticons.isEmpty { continue }
            result.append(Comment(
                id: item.id().isEmpty ? UUID().uuidString : item.id(),
                author: try userName(in: infoRow),
                date: parseDate(try infoRow?.select("time[datetime]").first()?.attr("datetime") ?? ""),
                text: text,
                emoticons: emoticons,
                avatar: avatar,
                depth: depth
            ))
        }
        return result
    }

    // MARK: - 메인 화면

    static func parseHome(html: String) throws -> HomeData {
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        let loggedIn = try !doc.select("a[href*=/u/logout]").isEmpty()
        var nickname: String?
        var points: String?
        if loggedIn, let a = try doc.select(".user-menu-parent a[href*=/u/@]").first() {
            let t = try a.text().trimmingCharacters(in: .whitespacesAndNewlines)
            nickname = t.isEmpty ? nil : t
            let menu = try doc.select(".user-menu-parent").first()?.text() ?? ""
            if let r = menu.range(of: #"[\d,]+\s*ⓟ"#, options: .regularExpression) { points = String(menu[r]) }
        }

        var subscribed: [ChannelLink] = []
        for a in try doc.select(".my-subscribe-channels a.channel") {
            guard let slug = channelSlug(try a.attr("href")) else { continue }
            let name = try a.select(".channel-name").first()?.text() ?? slug
            var icon: URL?
            if let img = try a.select("img").first() { icon = Arca.resolve(try img.attr("src")) }
            subscribed.append(ChannelLink(slug: slug, name: cleanChannelName(name), icon: icon))
        }

        // 상단 메뉴의 "구독 채널" / "주요 채널" 드롭다운
        var mainChannels: [ChannelLink] = []
        for dd in try doc.select(".navbar .nav-item.dropdown") {
            let label = try dd.select("a").first()?.text() ?? ""
            let isMain = label.contains("주요")
            let isSub = label.contains("구독")
            guard isMain || isSub else { continue }
            for a in try dd.select(".dropdown-menu a[href]") {
                guard let slug = channelSlug(try a.attr("href")) else { continue }
                let link = ChannelLink(slug: slug, name: cleanChannelName(try a.text()), icon: nil)
                if isMain {
                    if !mainChannels.contains(where: { $0.slug == slug }) { mainChannels.append(link) }
                } else if !subscribed.contains(where: { $0.slug == slug }) {
                    subscribed.append(link)
                }
            }
        }

        var boxes: [SummaryBox] = []
        for item in try doc.select(".board-summary .summary-item") {
            guard let titleA = try item.select("a.item-title").first(),
                  let slug = channelSlug(try titleA.attr("href")) else { continue }
            let channel = ChannelLink(slug: slug, name: cleanChannelName(try titleA.text()), icon: nil)
            var posts: [LinkItem] = []
            for a in try item.select(".link-list a[href]") {
                guard let url = Arca.resolve(try a.attr("href")) else { continue }
                let time = try a.select("time[datetime]").first()
                let date = parseDate(try time?.attr("datetime") ?? "")
                let timeText = try time?.text() ?? ""
                _ = try a.select(".leaf-info").remove()
                var title = try a.text()
                var count = 0
                if let r = title.range(of: #"\s*\[(\d+)\]\s*$"#, options: .regularExpression) {
                    count = Int(title[r].filter(\.isNumber)) ?? 0
                    title.removeSubrange(r)
                }
                title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                posts.append(LinkItem(url: url, title: title, detail: nil, commentCount: count, date: date, timeText: timeText))
            }
            if !posts.isEmpty { boxes.append(SummaryBox(channel: channel, posts: posts)) }
        }

        return HomeData(loggedIn: loggedIn, nickname: nickname, points: points, subscribed: subscribed,
                        mainChannels: mainChannels, boxes: boxes)
    }

    /// /api/notification 응답 (웹뷰가 JSON을 <pre>로 보여줘서 본문 글자만 꺼내 읽어요)
    static func parseNotifications(html: String) throws -> [NotificationItem] {
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        let text = try doc.body()?.text(trimAndNormaliseWhitespace: false) ?? ""
        guard let start = text.firstIndex(of: "{"), let data = String(text[start...]).data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["notifications"] as? [[String: Any]] else { throw LoaderError.parse }
        return list.map { n in
            let link = (n["link"] as? String).flatMap { Arca.resolve($0) }
            var date: Date?
            if let t = n["time"] as? String { date = parseDate(t) }
            else if let t = n["time"] as? Double { date = Date(timeIntervalSince1970: t > 1e11 ? t / 1000 : t) }
            let id = (n["id"].map { "\($0)" }) ?? UUID().uuidString
            let title = (n["title"] as? String) ?? ""
            let raw = ((n["type"] as? String) ?? (n["category"] as? String) ?? "").lowercased()
            let kind: String
            if raw.contains("mention") || raw.contains("call") || title.contains("호출") || title.contains("언급") { kind = "mention" }
            else if raw.contains("comment") || raw.contains("reply") || title.contains("댓글") || title.contains("답글") { kind = "comment" }
            else if raw.contains("article") || raw.contains("post") || title.contains("새 글") || title.contains("새글") { kind = "post" }
            else { kind = "etc" }
            return NotificationItem(id: id, username: n["username"] as? String, kind: kind, title: title, url: link,
                                    date: date, isRead: (n["isRead"] as? Bool) ?? false)
        }
    }

    /// 알림 / 스크랩 / 최근 읽은 글처럼 형식이 제각각인 페이지에서 글 링크만 모아요.
    static func parseLinks(html: String) throws -> [LinkItem] {
        let list = try parseList(html: html, channel: "")
        if !list.posts.isEmpty {
            return list.posts.map {
                LinkItem(url: Arca.postURL($0.channel, $0.id), title: $0.title,
                         detail: [$0.category, $0.author.isEmpty ? nil : $0.author].compactMap { $0 }.joined(separator: " · "),
                         commentCount: $0.commentCount, date: $0.date, timeText: $0.timeText)
            }
        }
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        let scope: Element? = try doc.select("article.board-article").first() ?? doc.select("main").first() ?? doc.body()
        guard let scope else { return [] }
        var seen = Set<String>()
        var result: [LinkItem] = []
        for a in try scope.select("a[href]") {
            let href = try a.attr("href")
            guard postRef(href) != nil, let url = Arca.resolve(href) else { continue }
            let title = try a.text().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !seen.contains(url.absoluteString) else { continue }
            seen.insert(url.absoluteString)
            // 가까운 조상에서 시간 찾기
            var time = try a.select("time[datetime]").first()
            var node: Element? = a.parent()
            var hops = 0
            while time == nil, let n = node, hops < 3 {
                time = try n.select("time[datetime]").first()
                node = n.parent()
                hops += 1
            }
            result.append(LinkItem(url: url, title: title, detail: nil, commentCount: 0,
                                   date: parseDate(try time?.attr("datetime") ?? ""),
                                   timeText: try time?.text() ?? ""))
        }
        return result
    }

    // MARK: - 도우미

    static func channelSlug(_ href: String) -> String? {
        guard let url = Arca.resolve(href), url.host?.hasSuffix("arca.live") == true else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, parts[0] == "b", parts[1] != "my" else { return nil }
        return parts[1]
    }

    /// "순애 채널 2" → "순애", "베스트 라이브" → 그대로
    static func cleanChannelName(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: #"\s*\d+$"#, with: "", options: .regularExpression)
        if t.hasSuffix(" 채널") { t = String(t.dropLast(3)) }
        return t
    }

    /// /b/채널/12345 → (채널, 12345)
    static func postRef(_ href: String) -> (channel: String, id: String)? {
        let path = href.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? href
        let parts = path.components(separatedBy: "/").filter { !$0.isEmpty }
        guard let bIndex = parts.firstIndex(of: "b"), parts.count > bIndex + 2 else { return nil }
        let id = parts[bIndex + 2]
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return (channel: parts[bIndex + 1], id: id)
    }

    static func userName(in el: Element?) throws -> String {
        guard let el else { return "" }
        if let f = try el.select("[data-filter]").first() {
            // "닉네임#12345" 처럼 고유번호가 붙어 있으면 떼요
            let v = try f.attr("data-filter")
                .replacingOccurrences(of: #"#\d+$"#, with: "", options: .regularExpression)
            if !v.isEmpty { return v }
        }
        let user = try el.select(".user-info").first() ?? el
        return try user.text().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// <pre> 안의 줄바꿈을 살려서 글자만 꺼내요.
    private static func preText(_ pre: Element) throws -> String {
        for br in try pre.select("br") { _ = try br.after(TextNode("\n", nil)) }
        let raw = try pre.text(trimAndNormaliseWhitespace: false)
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()

    static func parseDate(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }
}
