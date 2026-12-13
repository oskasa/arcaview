import Foundation

enum ArticleTemplate {
    static func render(_ d: PostDetail, fontSize: Double, loadingMore: Bool = false) -> String {
        var meta: [String] = []
        if !d.author.isEmpty { meta.append("<b>\(esc(d.author))</b>") }
        if d.date != nil { meta.append(esc(Arca.fullTime(d.date))) }
        if let v = d.views, !v.isEmpty { meta.append("조회 \(esc(v))") }
        if let r = d.rate, !r.isEmpty { meta.append("추천 \(esc(r))") }

        let comments = commentsHTML(d, loadingMore: loadingMore)

        return """
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>
        :root { color-scheme: light dark; --fg:#16161a; --sub:#8a8a92; --bg:#fff; --line:#e6e6ec; --accent:#3478f6; --card:#f3f3f7; }
        @media (prefers-color-scheme: dark) { :root { --fg:#ececf1; --sub:#8e8e96; --bg:#000; --line:#2a2a2e; --card:#1a1a1d; } }
        html,body { margin:0; background:var(--bg); color:var(--fg); }
        body { padding:16px 16px 60px; font-family:-apple-system, system-ui, sans-serif; font-size:\(Int(fontSize))px;
               line-height:1.65; word-break:break-word; overflow-wrap:anywhere; -webkit-text-size-adjust:100%; }
        h1.title { font-size:1.25em; line-height:1.4; margin:0 0 8px; }
        .cat { color:var(--accent); font-size:.8em; font-weight:600; margin-right:4px; }
        .meta { color:var(--sub); font-size:.8em; display:flex; flex-wrap:wrap; gap:4px 10px; padding-bottom:12px; border-bottom:1px solid var(--line); }
        .body { padding:16px 0 24px; }
        .body * { max-width:100% !important; }
        .body img, .body video { height:auto !important; border-radius:6px; }
        .body iframe { width:100% !important; aspect-ratio:16/9; height:auto !important; border:0; }
        .body p { margin:0 0 .4em; }
        .body a { color:var(--accent); }
        .body table { display:block; overflow-x:auto; }
        @media (prefers-color-scheme: dark) {
          .body [style*="color: rgb(0, 0, 0)"], .body [style*="color:#000"], .body font[color="#000000"] { color:var(--fg) !important; }
          .body [style*="background-color: rgb(255, 255, 255)"] { background-color:transparent !important; }
        }
        .chead { font-weight:700; padding:12px 0 4px; border-top:6px solid var(--card); margin:0 -16px; padding-left:16px; }
        .comment { padding:10px 0; border-bottom:1px solid var(--line); font-size:.92em; }
        .comment.reply { border-left:2px solid var(--line); padding-left:10px; }
        .cmeta { font-size:.82em; color:var(--sub); margin-bottom:3px; display:flex; align-items:center; gap:6px; }
        .avatar { width:22px; height:22px; border-radius:50%; object-fit:cover; background:var(--card); }
        .emos { display:flex; flex-wrap:wrap; gap:4px; }
        .loading { color:var(--sub); padding:14px 0; text-align:center; font-size:.85em; }
        .cmeta b { color:var(--fg); font-weight:600; }
        .emoticon { max-width:100px; max-height:100px; display:block; margin-top:4px; }
        .empty { color:var(--sub); padding:16px 0; text-align:center; }
        </style>
        </head><body>
        <h1 class="title">\(d.category.map { "<span class=\"cat\">[\(esc($0))]</span>" } ?? "")\(esc(d.title))</h1>
        <div class="meta">\(meta.map { "<span>\($0)</span>" }.joined())</div>
        <div class="body">\(d.bodyHTML)</div>
        <div class="chead">댓글 \(esc(d.commentCount ?? String(d.comments.count)))</div>
        <div id="comments">\(comments)</div>
        <script>
        document.querySelectorAll('.body video').forEach(function(v){ v.setAttribute('playsinline',''); v.muted = v.muted || v.hasAttribute('autoplay'); });
        document.addEventListener('click', function(e){
          var img = e.target.closest && e.target.closest('.body img');
          if (!img || img.classList.contains('emoticon') || img.classList.contains('arca-emoticon')) return;
          e.preventDefault(); e.stopPropagation();
          var a = img.closest('a');
          var href = a && a.getAttribute('href');
          var src = (href && /\\.(jpe?g|png|gif|webp)(\\?|$)|namu\\.la/i.test(href)) ? href : (img.currentSrc || img.src);
          window.webkit.messageHandlers.image.postMessage(src);
        }, true);
        </script>
        </body></html>
        """
    }

    static func commentsHTML(_ d: PostDetail, loadingMore: Bool) -> String {
        var html = ""
        if loadingMore {
            html += "<div class=\"loading\">이전 댓글 불러오는 중… (\(d.commentPages)페이지)</div>"
        }
        for c in d.comments {
            let pad = min(c.depth, 5) * 14
            var body = c.text.isEmpty ? "" : "<div class=\"ctext\">\(esc(c.text).replacingOccurrences(of: "\n", with: "<br>"))</div>"
            if !c.emoticons.isEmpty {
                body += "<div class=\"emos\">" + c.emoticons.map {
                    "<img class=\"emoticon\" loading=\"lazy\" src=\"\(esc($0.absoluteString))\">"
                }.joined() + "</div>"
            }
            let avatar = c.avatar.map { "<img class=\"avatar\" loading=\"lazy\" src=\"\(esc($0.absoluteString))\">" } ?? ""
            html += """
            <div class="comment\(c.depth > 0 ? " reply" : "")" style="margin-left:\(pad)px">
              <div class="cmeta">\(avatar)<b>\(esc(c.author))</b><span>\(esc(Arca.relativeTime(c.date, fallback: "")))</span></div>
              \(body)
            </div>
            """
        }
        if d.comments.isEmpty && !loadingMore {
            html += "<div class=\"empty\">아직 댓글이 없어요</div>"
        }
        return html
    }

    /// 문자열을 JS 문자열 리터럴로
    static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
