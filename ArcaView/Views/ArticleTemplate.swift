import Foundation

/// 글 화면 HTML. 공식 앱처럼: 머리말 → 본문 → 추천/비추 → 스크랩·공유 → 댓글
enum ArticleTemplate {
    static func render(_ d: PostDetail, fontSize: Double, loadingMore: Bool = false) -> String {
        let avatar = d.authorAvatar.map { "<img class=\"avatar\" src=\"\(esc($0.absoluteString))\">" } ?? "<span class=\"avatar ph\"></span>"
        var stats: [String] = []
        if let v = d.views, !v.isEmpty { stats.append("조회 \(esc(v))") }
        if let r = d.rate, !r.isEmpty { stats.append("추천 \(esc(r))") }
        let count = d.commentCount ?? String(d.comments.count)

        return """
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>
        :root { color-scheme: light dark; --fg:#17171c; --sub:#8a8a94; --bg:#fff; --line:#e7e7ee; --accent:#7b6cf6; --card:#f2f2f7; --bar:#ececf3; }
        @media (prefers-color-scheme: dark) { :root { --fg:#ececf2; --sub:#8f8f9a; --bg:#000; --line:#26262c; --card:#1c1c22; --bar:#2c2c34; --accent:#978cff; } }
        html,body { margin:0; background:var(--bg); color:var(--fg); }
        body { font-family:-apple-system, system-ui, sans-serif; font-size:\(Int(fontSize))px; line-height:1.65;
               word-break:break-word; overflow-wrap:anywhere; -webkit-text-size-adjust:100%; padding-bottom:120px; }
        .wrap { padding:0 16px; }
        a { color:var(--accent); }
        button { font:inherit; color:inherit; background:none; border:0; padding:0; }

        .head { padding:18px 16px 14px; border-bottom:1px solid var(--line); }
        .cat { color:var(--accent); font-size:.78em; font-weight:700; margin-bottom:4px; }
        h1 { font-size:1.3em; line-height:1.4; margin:0 0 12px; font-weight:600; }
        .who { display:flex; align-items:center; gap:7px; font-size:.86em; }
        .avatar { width:22px; height:22px; border-radius:6px; object-fit:cover; background:var(--card); flex:none; display:inline-block; }
        .row2 { display:flex; align-items:flex-end; justify-content:space-between; margin-top:6px; }
        .meta { color:var(--sub); font-size:.8em; line-height:1.8; }
        .pill { border:1.5px solid var(--accent); color:var(--accent); border-radius:999px; padding:3px 14px; font-size:.85em;
                font-weight:600; display:flex; gap:6px; align-items:center; }

        .body { padding:18px 16px 10px; }
        .body * { max-width:100% !important; }
        .body img, .body video { height:auto !important; }
        .body iframe { width:100% !important; aspect-ratio:16/9; height:auto !important; border:0; }
        /* 사진·영상은 여백 없이 화면 가로 꽉 차게 */
        .body img.full, .body video.full, .body iframe.full {
          display:block; width:100vw !important; max-width:100vw !important; height:auto;
          margin-left:calc(50% - 50vw) !important; margin-right:calc(50% - 50vw) !important; }
        .body iframe.full { height:calc(100vw * 9 / 16) !important; }
        .body img.full + br, .body video.full + br { display:none; }
        .body p { margin:0 0 .35em; }
        .body table { display:block; overflow-x:auto; }
        @media (prefers-color-scheme: dark) {
          .body [style*="color: rgb(0, 0, 0)"], .body [style*="color:#000"], .body font[color="#000000"] { color:var(--fg) !important; }
          .body [style*="background-color: rgb(255, 255, 255)"] { background-color:transparent !important; }
        }

        .votes { display:flex; justify-content:center; gap:34px; padding:26px 0 10px; }
        .vote { display:flex; flex-direction:column; align-items:center; gap:6px; }
        .vbox { width:62px; height:62px; border:1.5px solid var(--line); border-radius:18px; display:flex; align-items:center;
                justify-content:center; font-size:26px; transition:transform .1s; }
        .vote:active .vbox { transform:scale(.92); }
        .vote.up .num { color:var(--accent); font-weight:700; }
        .vote .num { font-size:.9em; color:var(--sub); }
        .tools { display:flex; justify-content:center; gap:10px; padding:12px 16px 22px; }
        .tool { border:1px solid var(--line); border-radius:999px; padding:6px 14px; font-size:.82em; color:var(--sub);
                display:flex; gap:6px; align-items:center; }
        .tool.on { color:var(--accent); border-color:var(--accent); }

        .chead { padding:22px 16px 10px; font-size:1em; font-weight:600; border-bottom:1px solid var(--line); }
        .chead b { color:var(--accent); font-weight:800; }
        .comment { padding:12px 16px; border-bottom:1px solid var(--line); }
        .comment.reply { margin-left:16px; padding-left:14px; border-left:2px solid var(--accent); }
        .cmeta { display:flex; align-items:center; gap:7px; font-size:.84em; }
        .cmeta .name { font-weight:600; }
        .cmeta .sp { flex:1; }
        .cmeta .rbtn { color:var(--accent); font-size:1.15em; padding:2px 6px; }
        .ctext { margin-top:6px; font-size:.95em; white-space:pre-wrap; }
        .emos { display:flex; flex-wrap:wrap; gap:4px; margin-top:6px; }
        .emoticon { width:100px; height:100px; object-fit:contain; }
        .cmeta .mbtn { color:var(--sub); font-size:1.1em; padding:2px 4px; letter-spacing:1px; }
        .ctime { color:var(--sub); font-size:.75em; margin-top:6px; }
        .empty, .loading { color:var(--sub); padding:22px 0; text-align:center; font-size:.88em; }
        </style>
        </head><body>
        <div class="head">
          \(d.category.map { "<div class=\"cat\">\(esc($0))</div>" } ?? "")
          <h1>\(esc(d.title))</h1>
          <div class="who">\(avatar)<span>\(esc(d.author))</span></div>
          <div class="row2">
            <div class="meta">\(esc(Arca.relativeTime(d.date, fallback: "")))<br>\(stats.joined(separator: " · "))</div>
            <button class="pill" onclick="goComments()">💬 <span>\(esc(count))</span></button>
          </div>
        </div>

        <div class="body">\(d.bodyHTML)</div>

        <div class="votes">
          <button class="vote up" onclick="act({type:'vote', up:true})">
            <div class="vbox">👍</div><div class="num" id="upCount">\(esc(d.rate ?? "0"))</div>
          </button>
          <button class="vote down" onclick="act({type:'vote', up:false})">
            <div class="vbox">👎</div><div class="num" id="downCount">\(esc(d.rateDown ?? "0"))</div>
          </button>
        </div>
        <div class="tools">
          <button class="tool" id="scrapBtn" onclick="act({type:'scrap'})">🔖 스크랩</button>
          <button class="tool" onclick="act({type:'share'})">📤 공유</button>
          <button class="tool" onclick="act({type:'report'})">🚨 신고</button>
        </div>

        <div class="chead" id="commentHead">댓글 <b>\(esc(count))</b>개</div>
        <div id="comments">\(commentsHTML(d, loadingMore: loadingMore))</div>

        <script>
        function act(o) { window.webkit.messageHandlers.action.postMessage(o); }
        function goComments() { document.getElementById('commentHead').scrollIntoView({behavior:'smooth'}); }
        document.querySelectorAll('.body video').forEach(function(v){ v.setAttribute('playsinline',''); v.classList.add('full'); });
        document.querySelectorAll('.body iframe').forEach(function(f){ f.classList.add('full'); });
        // 작은 그림(아카콘·아이콘)은 그대로, 큰 사진만 꽉 차게
        function fit(i) {
          if (i.classList.contains('arca-emoticon') || i.closest('.emoticon-wrapper')) return;
          var w = i.naturalWidth || parseInt(i.getAttribute('width') || '0', 10);
          if (!w || w >= 200) i.classList.add('full'); else i.classList.remove('full');
        }
        document.querySelectorAll('.body img').forEach(function(i){
          fit(i); if (!i.complete) i.addEventListener('load', function(){ fit(i); });
        });
        document.addEventListener('click', function(e){
          var t = e.target;
          var emo = t.closest && t.closest('#comments .emoticon');
          if (emo) { e.preventDefault(); act({type:'emoticon', id: emo.dataset.id || '', src: emo.currentSrc || emo.src}); return; }
          var rep = t.closest && t.closest('.rbtn');
          if (rep) { e.preventDefault(); act({type:'reply', id: rep.dataset.id, author: rep.dataset.author}); return; }
          var mb = t.closest && t.closest('.mbtn');
          if (mb) {
            e.preventDefault();
            var box = mb.closest('.comment'); var tx = box && box.querySelector('.ctext');
            act({type:'commentMenu', id: mb.dataset.id, author: mb.dataset.author, text: tx ? tx.innerText : ''});
            return;
          }
          var img = t.closest && t.closest('.body img');
          if (!img || img.classList.contains('arca-emoticon')) return;
          e.preventDefault(); e.stopPropagation();
          var a = img.closest('a');
          var href = a && a.getAttribute('href');
          var src = (href && /\\.(jpe?g|png|gif|webp)(\\?|$)|namu\\.la|ac\\.arca\\.live/i.test(href)) ? href : (img.currentSrc || img.src);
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
            let cid = c.id.hasPrefix("c_") ? String(c.id.dropFirst(2)) : c.id
            var body = c.text.isEmpty ? "" : "<div class=\"ctext\">\(esc(c.text))</div>"
            if !c.emoticons.isEmpty {
                body += "<div class=\"emos\">" + c.emoticons.map {
                    "<img class=\"emoticon\" loading=\"lazy\" data-id=\"\(esc($0.id ?? ""))\" src=\"\(esc($0.url.absoluteString))\">"
                }.joined() + "</div>"
            }
            let avatar = c.avatar.map { "<img class=\"avatar\" loading=\"lazy\" src=\"\(esc($0.absoluteString))\">" }
                ?? "<span class=\"avatar\"></span>"
            html += """
            <div class="comment\(c.depth > 0 ? " reply" : "")" id="\(esc(c.id))">
              <div class="cmeta">\(avatar)<span class="name">\(esc(c.author))</span><span class="sp"></span>
                <button class="rbtn" data-id="\(esc(cid))" data-author="\(esc(c.author))">↩︎</button>
                <button class="mbtn" data-id="\(esc(cid))" data-author="\(esc(c.author))">⋯</button></div>
              \(body)
              <div class="ctime">\(esc(Arca.relativeTime(c.date, fallback: "")))</div>
            </div>
            """
        }
        if d.comments.isEmpty && !loadingMore {
            html += "<div class=\"empty\">첫 댓글을 남겨보세요 (˶ᵔ ᵕ ᵔ˶)</div>"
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
