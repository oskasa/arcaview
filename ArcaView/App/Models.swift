import Foundation

struct Channel: Codable, Hashable, Identifiable {
    var slug: String
    var name: String
    var id: String { slug }

    static let defaults: [Channel] = [
        Channel(slug: "live", name: "베스트 라이브"),
        Channel(slug: "hotdeal", name: "핫딜"),
    ]
}

struct PostSummary: Identifiable, Hashable {
    let id: String
    let channel: String
    let title: String
    let category: String?
    let author: String
    let date: Date?
    let timeText: String
    let views: String
    let rate: String
    let commentCount: Int
    let thumbnail: URL?
    let hasMedia: Bool
    let extra: String?
    let isBest: Bool
}

struct ChannelCategory: Identifiable, Hashable {
    let name: String
    /// nil = 전체
    let value: String?
    var id: String { value ?? "" }
}

/// 채널 머리말: 아이콘, 위키, 구독/알림 버튼, 구독자 수
struct ChannelInfo {
    var icon: URL?
    var wikiURL: URL?
    var subscribeURL: URL?
    var subscribed: Bool
    var notifyURL: URL?
    var notified: Bool
    var stats: String?
    var about: String?
}

struct ChannelPage {
    var posts: [PostSummary]
    var notices: [PostSummary]
    var info: ChannelInfo?
    var channelName: String?
    var categories: [ChannelCategory]
}

struct Emoticon: Hashable {
    let url: URL
    let id: String?
}

struct NotificationItem: Identifiable, Hashable {
    let id: String
    let username: String?
    let kind: String
    let title: String
    let url: URL?
    let date: Date?
    let isRead: Bool

    func markedRead() -> NotificationItem {
        NotificationItem(id: id, username: username, kind: kind, title: title, url: url, date: date, isRead: true)
    }
}

struct PostDetail {
    let title: String
    let category: String?
    let author: String
    let authorAvatar: URL?
    let date: Date?
    let views: String?
    let rate: String?
    let rateDown: String?
    let commentCount: String?
    let bodyHTML: String
    var comments: [Comment]
    /// 댓글 페이지 수와 지금 받아온 페이지 (아카라이브는 마지막 페이지를 먼저 보여줘요)
    let commentPages: Int
    let commentPage: Int
}

struct Comment: Identifiable {
    let id: String
    let author: String
    let date: Date?
    let text: String
    let emoticons: [Emoticon]
    let avatar: URL?
    let depth: Int
}

/// 메인 화면용
struct HomeData {
    var loggedIn: Bool
    var nickname: String?
    var points: String?
    var subscribed: [ChannelLink]
    var mainChannels: [ChannelLink]
    var boxes: [SummaryBox]
}

struct ChannelLink: Identifiable, Hashable {
    let slug: String
    let name: String
    let icon: URL?
    var id: String { slug }
    var channel: Channel { Channel(slug: slug, name: name) }
}

struct SummaryBox: Identifiable {
    let channel: ChannelLink
    let posts: [LinkItem]
    var id: String { channel.slug }
}

/// 알림, 스크랩, 최근 읽은 글처럼 "글로 가는 링크" 한 줄
struct LinkItem: Identifiable, Hashable {
    let url: URL
    let title: String
    let detail: String?
    let commentCount: Int
    let date: Date?
    let timeText: String
    var id: String { url.absoluteString }
    var route: Route? { Route(arcaURL: url) }
}

struct IdentifiedURL: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
    init(_ url: URL) { self.url = url }
}

enum Route: Hashable {
    case channel(Channel)
    case post(channel: String, id: String, title: String?)
    case links(title: String, url: URL)

    /// arca.live 링크를 앱 안 화면으로 바꿔요. 못 바꾸면 nil.
    init?(arcaURL url: URL) {
        guard let host = url.host, host == "arca.live" || host.hasSuffix(".arca.live") else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, parts[0] == "b" else { return nil }
        let channel = parts[1]
        if parts.count >= 3, parts[2].allSatisfy(\.isNumber) {
            self = .post(channel: channel, id: parts[2], title: nil)
        } else if parts.count == 2 {
            self = .channel(Channel(slug: channel, name: channel))
        } else {
            return nil
        }
    }
}

enum Arca {
    static let base = URL(string: "https://arca.live")!

    static func channelURL(_ slug: String) -> URL { URL(string: "https://arca.live/b/\(slug)")! }
    static func postURL(_ channel: String, _ id: String) -> URL { URL(string: "https://arca.live/b/\(channel)/\(id)")! }
    static func writeURL(_ slug: String) -> URL { URL(string: "https://arca.live/b/\(slug)/write")! }
    static let loginURL = URL(string: "https://arca.live/u/login?goto=%2F")!
    static let notificationURL = URL(string: "https://arca.live/u/notification")!
    static let scrapURL = URL(string: "https://arca.live/u/scrap_list")!
    static let recentsURL = URL(string: "https://arca.live/u/recents")!
    static let subscribedURL = URL(string: "https://arca.live/b/my")!
    static func url(_ path: String) -> URL { URL(string: "https://arca.live" + path)! }

    /// Cloudflare 인증 쿠키는 UA에 묶이니까, 모든 웹뷰가 같은 꼬리표를 붙여요.
    static let applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"

    static func resolve(_ raw: String) -> URL? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("//") { return URL(string: "https:" + s) }
        return URL(string: s, relativeTo: base)?.absoluteURL
    }

    static func relativeTime(_ date: Date?, fallback: String) -> String {
        guard let date else { return fallback }
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "방금" }
        if diff < 3600 { return "\(Int(diff / 60))분 전" }
        if diff < 86400 { return "\(Int(diff / 3600))시간 전" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) ? "MM.dd" : "yy.MM.dd"
        return f.string(from: date)
    }

    static func fullTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f.string(from: date)
    }
}
