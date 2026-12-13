import Foundation
import SwiftSoup

/// 아카라이브 웹페이지 HTML → 앱 데이터.
/// 사이트 구조가 바뀌면 여기만 고치면 돼요.
enum ArcaParser {

    // MARK: - 글 목록

    static func parseList(html: String, channel: String) throws -> (posts: [PostSummary], channelName: String?) {
        let doc = try SwiftSoup.parse(html, "https://arca.live")
        var posts: [PostSummary] = []

        for row in try doc.select(".list-table .vrow, .article-list .vrow") {
            if row.hasClass("notice") || row.hasClass("head") || row.hasClass("notice-service") { continue }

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

            posts.append(PostSummary(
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
                extra: extra
            ))
        }

        var name = try doc.select(".board-title .title").first()?.attr("data-channel-name") ?? ""
        if name.isEmpty { name = try doc.select(".board-title .title").first()?.text() ?? "" }
        if name.isEmpty {
            name = (try doc.title()).components(separatedBy: " - ").first ?? ""
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (posts, name.isEmpty ? nil : name)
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

        return PostDetail(
            title: title.isEmpty ? (try doc.title()) : title,
            category: category,
            author: try userName(in: head?.select(".member-info").first()),
            date: parseDate(dateRaw),
            views: try info("조회수"),
            rate: try info("추천"),
            commentCount: try info("댓글"),
            bodyHTML: bodyHTML,
            comments: try parseComments(doc)
        )
    }

    static func parseComments(_ doc: Document) throws -> [Comment] {
        var result: [Comment] = []
        for item in try doc.select(".article-comment .list-area .comment-item") {
            let depth = max(0, try item.parents().filter { $0.hasClass("comment-wrapper") }.count - 1)
            let infoRow = try item.select(".info-row").first()
            let pre = try item.select(".message .text pre").first() ?? item.select(".text pre").first()
            let text = try pre.map(preText) ?? ""

            var emoticon: URL?
            if let emo = try item.select(".emoticon").first() {
                var src = try emo.attr("src")
                if src.isEmpty { src = try emo.attr("data-src") }
                if emo.tagName() == "video" {
                    let poster = try emo.attr("poster")
                    if !poster.isEmpty { src = poster }
                }
                emoticon = Arca.resolve(src)
            }

            if text.isEmpty && emoticon == nil { continue }
            result.append(Comment(
                id: item.id().isEmpty ? UUID().uuidString : item.id(),
                author: try userName(in: infoRow),
                date: parseDate(try infoRow?.select("time[datetime]").first()?.attr("datetime") ?? ""),
                text: text,
                emoticon: emoticon,
                depth: depth
            ))
        }
        return result
    }

    // MARK: - 도우미

    /// /b/채널/12345 → (채널, 12345)
    static func postRef(_ href: String) -> (channel: String, id: String)? {
        let path = href.components(separatedBy: "?").first ?? href
        let parts = path.components(separatedBy: "/").filter { !$0.isEmpty }
        guard let bIndex = parts.firstIndex(of: "b"), parts.count > bIndex + 2 else { return nil }
        let id = parts[bIndex + 2]
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return (channel: parts[bIndex + 1], id: id)
    }

    static func userName(in el: Element?) throws -> String {
        guard let el else { return "" }
        if let f = try el.select("[data-filter]").first() {
            let v = try f.attr("data-filter")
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
