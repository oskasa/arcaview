import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @State private var showAdd = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack(path: $router.path) {
            List {
                Section {
                    ForEach(store.favorites) { ch in
                        NavigationLink(value: Route.channel(ch)) {
                            HStack(spacing: 12) {
                                Text(String(ch.name.prefix(1)))
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.name).font(.body)
                                    Text("/b/\(ch.slug)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { store.favorites.remove(atOffsets: $0) }
                    .onMove { store.favorites.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("즐겨찾는 채널")
                } footer: {
                    Text("채널 안에서 ☆ 를 눌러도 여기에 추가돼요.")
                }
            }
            .navigationTitle("아카뷰")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    EditButton()
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .channel(let ch):
                    ChannelView(channel: ch)
                case .post(let ch, let id, let title):
                    PostView(channel: ch, postID: id, initialTitle: title)
                }
            }
            .sheet(isPresented: $showAdd) { AddChannelView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct AddChannelView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var name = ""

    private var slug: String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: s), url.host != nil, case .channel(let ch)? = Route(arcaURL: url) { return ch.slug }
        if let url = URL(string: s), url.host != nil, case .post(let ch, _, _)? = Route(arcaURL: url) { return ch }
        let cleaned = s.replacingOccurrences(of: "/b/", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return cleaned.isEmpty || cleaned.contains("/") || cleaned.contains(" ") ? nil : cleaned
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("채널 주소 또는 아이디 (예: hotdeal)", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("표시할 이름 (비우면 아이디)", text: $name)
                } footer: {
                    Text("arca.live/b/ 뒤에 오는 부분이 채널 아이디예요. 링크를 통째로 붙여넣어도 돼요.")
                }
                if let slug {
                    Section {
                        Button("바로 열어보기") {
                            dismiss()
                            router.path.append(Route.channel(Channel(slug: slug, name: name.isEmpty ? slug : name)))
                        }
                    }
                }
            }
            .navigationTitle("채널 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가") {
                        if let slug, !store.isFavorite(slug) {
                            store.favorites.append(Channel(slug: slug, name: name.isEmpty ? slug : name))
                        }
                        dismiss()
                    }
                    .disabled(slug == nil)
                }
            }
        }
    }
}
