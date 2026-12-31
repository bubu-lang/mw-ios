import ImageIO
import UIKit

actor ImagePipeline {
    private let client: any ImageFetching
    private let cache = NSCache<NSString, UIImage>()
    private let disk: ImageDiskCache

    private struct Load {
        let id: UUID
        let task: Task<Void, Never>
        let priority: ImagePriority
        var readers: [UUID: CheckedContinuation<UIImage, Error>] = [:]
    }

    private var pending: [ImageSource: Load] = [:]

    init(client: any ImageFetching, disk: ImageDiskCache = .shared) {
        self.client = client
        self.disk = disk
        cache.totalCostLimit = 80 * 1024 * 1024
        cache.countLimit = 240
    }

    func hasOriginal(_ source: ImageSource) async -> Bool {
        if cached(source) != nil { return true }
        // Join a running prefetch without queuing behind unrelated disk work.
        if pending[source] != nil { return false }
        return await disk.contains(source)
    }

    func recordAccess(_ source: ImageSource) async {
        guard !Task.isCancelled else { return }
        await disk.touch(source)
    }

    func cached(_ source: ImageSource) -> UIImage? {
        cache.object(forKey: source.path as NSString)
    }

    func image(for source: ImageSource, prefetch: Bool = false) async throws -> UIImage {
        try Task.checkCancellation()
        if let image = cached(source) {
            Task(priority: .utility) { await disk.touch(source) }
            return image
        }
        let reader = UUID()
        // Each view can stop waiting immediately without killing another view's download.
        let image: UIImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if let priority = pending[source]?.priority {
                    if !prefetch { Task { await priority.promote() } }
                } else {
                    pending[source] = start(source, prefetch: prefetch)
                }
                pending[source]?.readers[reader] = continuation
            }
        } onCancel: {
            Task { await self.cancel(source, reader: reader, prefetch: prefetch) }
        }
        try Task.checkCancellation()
        return image
    }

    private func start(_ source: ImageSource, prefetch: Bool) -> Load {
        let id = UUID()
        let priority = ImagePriority(prefetch: prefetch)
        let task = Task.detached(priority: prefetch ? .utility : .userInitiated) { [client, disk] in
            do {
                try Task.checkCancellation()
                let image: UIImage
                if let hit = try await Self.diskImage(source, disk: disk) {
                    image = hit
                } else {
                    try Task.checkCancellation()
                    let data = try await client.imageData(source, priority: priority)
                    try Task.checkCancellation()
                    guard let decoded = Self.decode(data, source) else { throw ServiceFailure.image }
                    try Task.checkCancellation()
                    image = decoded
                    await disk.write(data, for: source)
                }
                try Task.checkCancellation()
                await self.finish(source, id: id, result: .success(image))
            } catch {
                await self.finish(source, id: id, result: .failure(error))
            }
        }
        return Load(id: id, task: task, priority: priority)
    }

    private func finish(_ source: ImageSource, id: UUID, result: Result<UIImage, Error>) {
        guard let load = pending[source], load.id == id else { return }
        pending[source] = nil
        if case .success(let image) = result {
            let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? dataCostFallback
            if cost <= cache.totalCostLimit {
                cache.setObject(image, forKey: source.path as NSString, cost: cost)
            }
        }
        for reader in load.readers.values { reader.resume(with: result) }
    }

    private func cancel(_ source: ImageSource, reader: UUID, prefetch: Bool) {
        guard let waiter = pending[source]?.readers.removeValue(forKey: reader) else { return }
        waiter.resume(throwing: CancellationError())
        guard let load = pending[source], load.readers.isEmpty else { return }
        if prefetch {
            // Let the newly focused page take over before the next 180 ms debounce expires.
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                cancelIfUnused(source, id: load.id)
            }
        } else {
            cancelIfUnused(source, id: load.id)
        }
    }

    private func cancelIfUnused(_ source: ImageSource, id: UUID) {
        guard let load = pending[source], load.id == id, load.readers.isEmpty else { return }
        pending[source] = nil
        load.task.cancel()
    }

    static func diskImage(_ source: ImageSource, disk: ImageDiskCache) async throws -> UIImage? {
        guard let data = await disk.read(source) else { return nil }
        try Task.checkCancellation()
        if let image = decode(data, source) { return image }
        try Task.checkCancellation()
        await disk.removeCorrupt(source, matching: data)
        return nil
    }

    private static func decode(_ data: Data, _ source: ImageSource) -> UIImage? {
        guard let input = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let maximum: Int
        switch source {
        case .thumbnail: maximum = 2048
        case .photo: maximum = 4096
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximum
        ]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(input, 0) == .statusComplete else { return nil }
        return UIImage(cgImage: bitmap)
    }

    private var dataCostFallback: Int { 1024 * 1024 }
}
