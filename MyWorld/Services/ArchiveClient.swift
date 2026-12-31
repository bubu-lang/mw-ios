import AVFoundation
import Foundation

enum ServiceFailure: Error, Equatable {
    case forbidden, invalidInput, keychain, network, format, storage, image
    case http(Int)

    var message: String {
        switch self {
        case .forbidden: return "令牌已失效，请重新输入。"
        case .invalidInput: return "请粘贴令牌本身，不要包含链接、空格或 Cookie 名。"
        case .keychain: return "无法访问钥匙串，请解锁设备后重试。"
        case .network: return "网络连接失败，请检查连接后重试。"
        case .format: return "索引格式异常，未覆盖本机数据。"
        case .storage: return "无法读写本机数据，请检查设备空间和解锁状态。"
        case .image: return "图片加载失败"
        case .http(let code): return "服务器暂时无法提供内容（\(code)）。"
        }
    }
}

// Promotion may precede task creation (e.g. while the disk lookup is pending).
// Keep it attached to this transfer instead of looking up every task with the same URL.
actor ImagePriority {
    private(set) var prefetch: Bool
    private weak var task: URLSessionTask?

    init(prefetch: Bool) { self.prefetch = prefetch }

    func attach(_ task: URLSessionTask) {
        self.task = task
        task.priority = prefetch ? URLSessionTask.lowPriority : URLSessionTask.highPriority
    }

    func promote() {
        prefetch = false
        task?.priority = URLSessionTask.highPriority
    }
}

// The session and all per-image delegates enforce the same redirect policy.
private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
    private let priority: ImagePriority?

    init(priority: ImagePriority? = nil) {
        self.priority = priority
        super.init()
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let priority else { return }
        if task.originalRequest?.networkServiceType == .background {
            task.priority = URLSessionTask.lowPriority
        }
        Task { await priority.attach(task) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum ImageSource: Hashable, Sendable {
    enum Width: Int, Sendable { case small = 208, medium = 416, large = 640 }
    case thumbnail(Int, Width)
    case photo(Int)

    var path: String {
        switch self {
        case .thumbnail(let id, let width): return "/thumb/\(id)?w=\(width.rawValue)"
        case .photo(let id): return "/photo/\(id)"
        }
    }
}

protocol ArchiveFetching: Sendable {
    func fetch(since: Int?) async throws -> ArchivePacket
}

protocol ImageFetching: Sendable {
    func imageData(_ source: ImageSource, priority: ImagePriority?) async throws -> Data
}

final class ArchiveClient: ArchiveFetching, ImageFetching, @unchecked Sendable {
    let id = UUID()
    private let credential: String
    private let session: URLSession
    private let rejected: @MainActor @Sendable (UUID) -> Void
    private static let host = "drive.snaptiksave.pro"

    init(credential: String, configuration: URLSessionConfiguration = .ephemeral,
         rejected: @escaping @MainActor @Sendable (UUID) -> Void) throws {
        guard !credential.isEmpty,
              !credential.contains("://"), !credential.hasPrefix("tgdrive="),
              credential.utf8.allSatisfy({ (33...126).contains($0) && ![34, 44, 59, 92].contains($0) })
        else { throw ServiceFailure.invalidInput }
        self.credential = credential
        self.rejected = rejected
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 35
        session = URLSession(configuration: configuration, delegate: RedirectPolicy(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func cancel() { session.invalidateAndCancel() }

    private func url(_ path: String) throws -> URL {
        guard let url = URL(string: "https://" + Self.host + path) else { throw ServiceFailure.format }
        return url
    }

    private func request(_ path: String) throws -> URLRequest {
        var request = URLRequest(url: try url(path))
        request.httpShouldHandleCookies = false
        request.setValue("tgdrive=" + credential, forHTTPHeaderField: "Cookie")
        return request
    }

    private func get(_ path: String, priority: ImagePriority? = nil) async throws -> Data {
        var resource = try request(path)
        if let priority, await priority.prefetch { resource.networkServiceType = .background }
        try Task.checkCancellation()
        let delegate = priority.map { RedirectPolicy(priority: $0) }
        let (data, response) = try await session.data(for: resource, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw ServiceFailure.network }
        if http.statusCode == 403 {
            await rejected(id)
            throw ServiceFailure.forbidden
        }
        guard (200...299).contains(http.statusCode) else { throw ServiceFailure.http(http.statusCode) }
        return data
    }

    func fetch(since: Int?) async throws -> ArchivePacket {
        let path = since.map { "/arch/delta?since=\($0)" } ?? "/arch/index.json"
        let data = try await get(path)
        guard let packet = try? JSONDecoder().decode(ArchivePacket.self, from: data),
              (since == nil ? packet.containsMediaList : packet.containsDelta) else { throw ServiceFailure.format }
        return packet
    }

    func imageData(_ source: ImageSource, priority: ImagePriority? = nil) async throws -> Data {
        try await get(source.path, priority: priority)
    }

    // AVFoundation owns Range negotiation. Use its public cookie option to
    // authenticate the initial request as well as later seeks.
    func asset(for messageID: Int) throws -> AVURLAsset {
        guard let cookie = HTTPCookie(properties: [
            .domain: Self.host, .path: "/", .secure: "TRUE", .name: "tgdrive", .value: credential
        ]) else { throw ServiceFailure.invalidInput }
        let location = try url("/stream/\(messageID)")
        return AVURLAsset(url: location, options: [AVURLAssetHTTPCookiesKey: [cookie]])
    }

    func rejectPlayback() async { await rejected(id) }

    // Some AVPlayer failures have no HTTP status in their error log.
    func checkPlaybackAccess(_ messageID: Int) async {
        guard var probe = try? request("/stream/\(messageID)") else { return }
        probe.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        guard let (_, response) = try? await session.bytes(for: probe),
              (response as? HTTPURLResponse)?.statusCode == 403 else { return }
        await rejected(id)
    }
}
