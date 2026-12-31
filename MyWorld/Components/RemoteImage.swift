import SwiftUI

@MainActor
struct RemoteImage: View {
    @Environment(WorldStore.self) private var store
    let source: ImageSource
    var mode: ContentMode = .fit
    var zoomable = false
    var decorative = false
    var onImageSize: ((CGSize) -> Void)?
    @State private var bitmap: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    private struct Request: Equatable {
        let source: ImageSource
        let attempt: Int
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let bitmap {
                    if zoomable {
                        ZoomImage(image: bitmap)
                    } else {
                        Image(uiImage: bitmap)
                            .resizable().aspectRatio(contentMode: mode)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else if failed && !decorative {
                    if case .photo = source {
                        Button { attempt += 1 } label: {
                            Label("重新加载图片", systemImage: "arrow.clockwise")
                                .foregroundStyle(.white)
                                .padding(12).background(.black.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        // Thumbnails are links to content. Don't nest a retry
                        // button in a link. A successful pull-to-refresh retries them.
                        VStack(spacing: 4) {
                            Image(systemName: "photo.badge.exclamationmark")
                            if proxy.size.width >= 80 && proxy.size.height >= 64 {
                                Text("下拉重试").font(.caption2)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(8).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("缩略图未加载，下拉刷新重试")
                    }
                } else if !decorative {
                    ProgressView().tint(.white)
                        .padding(7).background(.black.opacity(0.45), in: Circle())
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .onChange(of: store.revision) { _, _ in
            if failed { attempt += 1 }
        }
        .onDisappear { bitmap = nil }
        .task(id: Request(source: source, attempt: attempt)) {
            bitmap = nil
            failed = false
            do {
                let image = try await store.images.image(for: source)
                try Task.checkCancellation()
                bitmap = image
                onImageSize?(image.size)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

@MainActor
struct MediaBackdrop: View {
    let media: Media
    var usePhoto = false

    var body: some View {
        Color.black.overlay {
            if media.kind == .image || media.hasThumb {
                RemoteImage(source: usePhoto ? .photo(media.id) : .thumbnail(media.id, .medium),
                            mode: .fill, decorative: true)
                    .blur(radius: 28, opaque: true)
                    .opacity(0.52)
            } else {
                LinearGradient(colors: [.ocean.opacity(0.5), .black], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
struct CoverImage: View {
    let media: Media
    var width: ImageSource.Width = .medium
    var mode: ContentMode = .fit
    var onImageSize: ((CGSize) -> Void)?

    var body: some View {
        Color.surface.overlay {
            if media.kind == .image || media.hasThumb {
                RemoteImage(source: .thumbnail(media.id, width), mode: mode, onImageSize: onImageSize)
            } else {
                Image(systemName: media.kind == .audio ? "waveform" : "video")
                    .font(.title).foregroundStyle(.secondary)
            }
        }
    }
}
