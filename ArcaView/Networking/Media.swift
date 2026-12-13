import SwiftUI
import Photos

enum ImageFetcher {
    private static let cache = NSCache<NSURL, UIImage>()

    /// 이미지 CDN은 Referer가 arca.live여야 잘 줘요.
    static func data(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("https://arca.live/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func thumbnail(_ url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let data = try? await data(url), let image = UIImage(data: data) else { return nil }
        let thumb = await image.byPreparingThumbnail(ofSize: CGSize(width: 180, height: 180)) ?? image
        cache.setObject(thumb, forKey: url as NSURL)
        return thumb
    }
}

struct RemoteImage: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: url) { image = await ImageFetcher.thumbnail(url) }
    }
}

enum PhotoSaver {
    enum SaveError: LocalizedError {
        case denied
        var errorDescription: String? { "사진 접근 권한이 없어요. 설정에서 허용해 주세요." }
    }

    static func isVideo(_ url: URL) -> Bool {
        ["mp4", "webm", "mov"].contains(url.pathExtension.lowercased())
    }

    static func save(from url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.denied }
        let data = try await ImageFetcher.data(url)
        let videoFile: URL? = try {
            guard isVideo(url) else { return nil }
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(url.pathExtension.lowercased() == "mov" ? "mov" : "mp4")
            try data.write(to: file)
            return file
        }()
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            if let videoFile {
                req.addResource(with: .video, fileURL: videoFile, options: nil)
            } else {
                req.addResource(with: .photo, data: data, options: nil)
            }
        }
    }
}
