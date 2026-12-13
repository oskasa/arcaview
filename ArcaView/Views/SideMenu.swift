import SwiftUI

/// 홈 왼쪽 위 ☰ 메뉴: 프로필·포인트, 바로가기, 테마, 사이트 메뉴
struct SideMenuView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// 고른 화면을 홈 내비게이션으로 넘겨줘요 (닫힌 뒤에 이동)
    let onRoute: (Route) -> Void
    let onWeb: (URL) -> Void
    let onSettings: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if store.loggedIn == true, let nick = store.nickname {
                        Button { go(web: Arca.url("/u/@" + (nick.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nick))) } label: {
                            HStack(spacing: 12) {
                                ChannelIcon(name: nick, icon: nil, size: 48)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(nick).font(.headline).foregroundStyle(.primary)
                                    if let p = store.points {
                                        Text(p).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                                    } else {
                                        Text("내 프로필 보기").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        Button { go(web: Arca.loginURL) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("로그인하기").font(.headline).foregroundStyle(.primary)
                                    Text("구독·알림·스크랩을 쓰려면 로그인해 주세요").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    HStack(spacing: 0) {
                        quick("스크랩", "bookmark.fill") { go(Route.links(title: "스크랩", url: Arca.scrapURL)) }
                        quick("최근 본 글", "clock.fill") { go(Route.links(title: "최근 읽은 글", url: Arca.recentsURL)) }
                        quick(store.themeName, themeIcon) { store.cycleTheme() }
                        quick("알림", "bell.fill") { go(Route.links(title: "알림", url: Arca.notificationURL)) }
                    }
                    .padding(.vertical, 4)
                }

                Section("둘러보기") {
                    row("구독 채널 글 모아보기", "rectangle.stack.fill") { go(Route.channel(Channel(slug: "my", name: "구독 채널 글"))) }
                    row("베스트 라이브", "flame.fill") { go(Route.channel(Channel(slug: "live", name: "베스트 라이브"))) }
                    row("개념글 모음", "star.fill") { go(Route.channel(Channel(slug: "headline", name: "개념글 모음"))) }
                }

                Section("아카라이브") {
                    row("아카콘 상점", "face.smiling") { go(web: Arca.url("/e/")) }
                    row("포인트 내역", "p.circle") { go(web: Arca.url("/u/point_history")) }
                    row("나의 신고 목록", "exclamationmark.bubble") { go(web: Arca.url("/u/reports")) }
                    row("사이트 설정", "slider.horizontal.3") { go(web: Arca.url("/settings")) }
                }

                Section {
                    row("앱 설정", "gearshape") { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onSettings() } }
                }
            }
            .navigationTitle("메뉴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
        }
    }

    private var themeIcon: String {
        switch store.theme {
        case "light": return "sun.max.fill"
        case "dark": return "moon.fill"
        default: return "circle.lefthalf.filled"
        }
    }

    private func go(_ route: Route) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onRoute(route) }
    }

    private func go(web url: URL) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onWeb(url) }
    }

    private func quick(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2).foregroundStyle(.primary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
    }

    private func row(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

/// 홈 🔍: 채널 찾기 (아는 채널에서 고르거나, 주소(slug)로 바로 가기)
struct ChannelFinderView: View {
    let known: [ChannelLink]
    let onPick: (Channel) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var filtered: [ChannelLink] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return known }
        return known.filter { $0.name.lowercased().contains(q) || $0.slug.lowercased().contains(q) }
    }

    /// 입력한 글자가 채널 주소처럼 생겼으면 (영문/숫자/_/-) 바로 가기 후보
    private var slugCandidate: String? {
        var q = text.trimmingCharacters(in: .whitespaces)
        if let r = q.range(of: "arca.live/b/") { q = String(q[r.upperBound...]) }
        q = q.components(separatedBy: CharacterSet(charactersIn: "/?#")).first ?? q
        guard !q.isEmpty, q.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { return nil }
        return q
    }

    var body: some View {
        NavigationStack {
            List {
                if let s = slugCandidate, !known.contains(where: { $0.slug == s }) {
                    Button { pick(Channel(slug: s, name: s)) } label: {
                        Label("arca.live/b/\(s) 열기", systemImage: "arrow.right.circle.fill")
                    }
                }
                Section(text.isEmpty ? "내 채널 · 주요 채널" : "검색 결과") {
                    ForEach(filtered, id: \.slug) { ch in
                        Button { pick(Channel(slug: ch.slug, name: ch.name)) } label: {
                            HStack(spacing: 12) {
                                RoundChannelIcon(name: ch.name, icon: ch.icon, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.name).foregroundStyle(.primary)
                                    Text(ch.slug).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if filtered.isEmpty {
                        Text("목록에 없는 채널은 채널 주소(영문)를 입력해 주세요")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "채널 이름이나 주소")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) {
                if let first = filtered.first { pick(Channel(slug: first.slug, name: first.name)) }
                else if let s = slugCandidate { pick(Channel(slug: s, name: s)) }
            }
            .navigationTitle("채널 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("닫기") { dismiss() } }
            }
        }
    }

    private func pick(_ c: Channel) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPick(c) }
    }
}
