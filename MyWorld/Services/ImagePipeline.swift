import ImageIO
import UIKit

actor ImagePipeline {
    private let client: ArchiveClient
    private let cache = NSCache<NSString, UIImage>()
    private var pending: [ImageSource: Task<UIImage, Error>] = [:]

    init(client: ArchiveClient) {
        self.client = client
        cache.totalCostLimit = 80 * 1024 * 1024
        cache.countLimit = 240
    }

    func image(for source: ImageSource) async throws -> UIImage {
        let key = source.path as NSString
        if let image = cache.object(forKey: key) { return image }
        if let task = pending[source] { return try await task.value }

        let task = Task<UIImage, Error> { [client] in
            let data = try await client.imageData(source)
            guard let input = CGImageSourceCreateWithData(data as CFData, nil) else {
                throw ServiceFailure.image
            }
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
            guard let bitmap = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary)
            else { throw ServiceFailure.image }
            return UIImage(cgImage: bitmap)
        }
        pending[source] = task
        defer { pending[source] = nil }
        let image = try await task.value
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? dataCostFallback
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    private var dataCostFallback: Int { 1024 * 1024 }
}
