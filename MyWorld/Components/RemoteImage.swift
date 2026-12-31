import SwiftUI

struct ImageStages {
    let source: ImageSource
    let preview: ImageSource?

    init(_ source: ImageSource, home: Bool) {
        self.source = source
        if home, case .photo(let id) = source { preview = .thumbnail(id, .large) }
        else { preview = nil }
    }

    func shows(_ displayed: ImageSource?) -> Bool {
        guard let displayed else { return false }
        return displayed == source || displayed == preview
    }

    func accepts(_ incoming: ImageSource, replacing displayed: ImageSource?) -> Bool {
        incoming == source || (incoming == preview && displayed != source)
    }

    func layoutSize(decoded: CGSize, media: CGSize?, replacing displayed: ImageSource?,
                    previous: CGSize?) -> CGSize {
        guard preview != nil else { return decoded }
        // Thumbnail rounding must not move the foreground when the original arrives.
        if shows(displayed), let previous { return previous }
        guard let media, media.width > 0, media.height > 0,
              media.width.isFinite, media.height.isFinite else { return decoded }
        // ImageIO applies orientation before returning a bitmap.
        if (media.width > media.height && decoded.width < decoded.height) ||
            (media.width < media.height && decoded.width > decoded.height) {
            return CGSize(width: media.height, height: media.width)
        }
        return media
    }
}

@MainActor
struct RemoteImage: View {
    @Environment(WorldStore.self) private var store
    let source: ImageSource
    var mode: ContentMode = .fit
    var zoomable = false
    var decorative = false
    var blurredBackdrop = false
    var homeInsets: HomeInsets?
    var onImageSize: ((CGSize) -> Void)?
    var load = true
    var mediaSize: CGSize?
    @State private var picture: Picture?
    @State private var activeRequest: Request?
    @State private var failed = false
    @State private var attempt = 0

    private struct Picture {
        let source: ImageSource
        let bitmap: UIImage
        let layoutSize: CGSize
    }

    private struct Request: Equatable {
        let source: ImageSource
        let attempt: Int
        let load: Bool
        let ready: Bool
    }

    private var stages: ImageStages { ImageStages(source, home: homeInsets != nil) }

    var body: some View {
        let key = Request(source: source, attempt: attempt, load: load,
                          ready: !load && store.playback.ready == source)
        return GeometryReader { proxy in
            ZStack {
                if let picture, stages.shows(picture.source) {
                    let bitmap = picture.bitmap
                    if blurredBackdrop {
                        BlurredImage(bitmap: bitmap)
                    }
                    if zoomable {
                        ZoomImage(image: bitmap)
                    } else if mode == .fit {
                        let frame = MediaLayout.foreground(picture.layoutSize, in: proxy.size, insets: homeInsets)
                        Image(uiImage: bitmap).resizable()
                            .aspectRatio(contentMode: picture.source == stages.preview ? .fill : .fit)
                            .frame(width: frame.width, height: frame.height)
                            .clipped()
                            .position(x: frame.midX, y: frame.midY)
                    } else {
                        Image(uiImage: bitmap)
                            .resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else if load && !decorative && !(failed && activeRequest == key) {
                    ProgressView().tint(.white)
                        .padding(7).background(.black.opacity(0.45), in: Circle())
                }
                // If only the original failed, leave the preview visible behind the retry.
                if failed && activeRequest == key && !decorative {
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
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .onChange(of: store.revision) { _, _ in
            if failed { attempt += 1 }
        }
        .task(id: key) {
            guard !Task.isCancelled else { return }
            activeRequest = key
            failed = false
            if picture?.source == source {
                if load { await store.images.recordAccess(source) }
                return
            }
            if !load {
                if let image = await store.images.cached(source) { show(image, source, key) }
                return
            }
            let success: Bool
            if let preview = stages.preview, picture?.source != preview,
               !(await store.images.hasOriginal(source)) {
                // Race cold requests so a slow thumbnail never delays the original.
                async let small = fetch(preview, key)
                success = await fetch(source, key)
                if !success { _ = await small }
            } else {
                success = await fetch(source, key)
            }
            guard !Task.isCancelled, activeRequest == key else { return }
            failed = !success
        }
    }

    private func fetch(_ candidate: ImageSource, _ key: Request) async -> Bool {
        do {
            let image = try await store.images.image(for: candidate)
            show(image, candidate, key)
            return true
        } catch {
            return false
        }
    }

    private func show(_ image: UIImage, _ candidate: ImageSource, _ key: Request) {
        guard !Task.isCancelled, activeRequest == key,
              stages.accepts(candidate, replacing: picture?.source) else { return }
        let size = stages.layoutSize(decoded: image.size, media: mediaSize,
                                     replacing: picture?.source, previous: picture?.layoutSize)
        picture = Picture(source: candidate, bitmap: image, layoutSize: size)
        onImageSize?(image.size)
    }
}

private extension View {
    func softenedBackdrop() -> some View {
        clipped()
            .blur(radius: 28, opaque: true)
            .saturation(0.72)
            .opacity(0.34)
    }
}

struct BlurredImage: View {
    let bitmap: UIImage

    var body: some View {
        Color.black.overlay {
            Color.clear.overlay { Image(uiImage: bitmap).resizable().scaledToFill() }
                .softenedBackdrop()
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
struct MediaBackdrop: View {
    let media: Media
    var load = true
    var width: ImageSource.Width = .medium

    var body: some View {
        Color.black.overlay {
            if media.hasThumb {
                RemoteImage(source: .thumbnail(media.id, width),
                            mode: .fill, decorative: true, load: load)
                    .softenedBackdrop()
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
