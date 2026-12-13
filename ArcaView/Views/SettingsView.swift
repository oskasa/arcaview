import SwiftUI
import WebKit

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showLogin = false
    @State private var confirmLogout = false
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("계정") {
                    Button { showLogin = true } label: { Label("로그인 / 내 정보", systemImage: "person.crop.circle") }
                    Button(role: .destructive) { confirmLogout = true } label: {
                        Label("로그아웃 (쿠키 전부 삭제)", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("본문 글자 크기: \(Int(store.fontSize))")
                        Slider(value: $store.fontSize, in: 12...26, step: 1)
                    }
                    Toggle("길게 눌렀을 때 사진 미리보기", isOn: $store.showThumbnails)
                } header: {
                    Text("보기")
                }
                Section {
                    Text("아카뷰 0.1.0 · 아카라이브 비공식 뷰어")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let toast {
                    Text(toast).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
            .sheet(isPresented: $showLogin) { WebSheet(url: Arca.loginURL, title: "로그인") }
            .confirmationDialog("정말 로그아웃할까요?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("로그아웃", role: .destructive) {
                    let store = WKWebsiteDataStore.default()
                    store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                        toast = "로그아웃했어요"
                    }
                }
            }
        }
    }
}
