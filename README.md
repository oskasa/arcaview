# 아카뷰 (ArcaView)

아카라이브 비공식 iOS 뷰어. 웹페이지를 읽어서 네이티브 화면으로 다시 그려요.

## 기능
- 즐겨찾는 채널 목록 (추가 / 삭제 / 순서 바꾸기, 링크 붙여넣기로 추가)
- 글 목록: 무한 스크롤, 당겨서 새로고침, 개념글만, 채널 안 검색, 썸네일, 핫딜 가격 표시
- 글 보기: 다크모드, 글자 크기 조절, 댓글(대댓글 들여쓰기, 아카콘)
- 짤 탭 → 전체화면 (확대, 움짤 재생, 사진 앱에 저장, 공유)
- 본문 속 아카라이브 링크는 앱 안에서 열림
- 로그인 / 글쓰기 / 댓글 쓰기 / 추천은 앱 안 웹페이지로 (쿠키가 공유돼서 한 번 로그인하면 계속 유지돼요)

## 어떻게 동작하나요
아카라이브는 Cloudflare 뒤에 있어서 일반 HTTP 요청은 막혀요.
그래서 화면에 안 보이는 `WKWebView`(Safari 엔진)로 페이지를 열고, HTML만 꺼내서 `SwiftSoup`으로 파싱해요.
인증이 오래 걸리면 인증 화면이 뜨니까 통과하고 닫으면 다시 불러와요.

사이트 구조가 바뀌어서 목록이나 글이 안 보이면 `ArcaView/Parsing/ArcaParser.swift`만 고치면 돼요.

## IPA 만들기 (Mac 없이)
1. 이 폴더를 GitHub 저장소로 푸시해요 (비공개 저장소도 OK).
2. **Actions** 탭 → `Build unsigned IPA` 가 자동으로 돌아요.
3. 끝나면 실행 결과 페이지 아래 **Artifacts** 에서 `ArcaView-ipa` 를 받아 압축을 풀어요.
4. AltStore / Sideloadly / TrollStore 등으로 설치하면 끝.

## Mac에서 직접 빌드
```sh
brew install xcodegen
xcodegen generate
open ArcaView.xcodeproj
```

## 아직 없는 것
- 댓글이 여러 페이지인 글은 첫 화면에 나오는 댓글만 보여요
- 알림, 스크랩, 차단 목록
