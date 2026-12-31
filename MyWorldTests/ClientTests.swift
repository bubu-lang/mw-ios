import XCTest
@testable import MyWorld

// Session-local interception. This protocol handles every request in these
// tests without opening a connection or producing a request dump.
private final class OfflineProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, url.scheme == "https",
              request.value(forHTTPHeaderField: "Cookie")?.hasPrefix("tgdrive=") == true,
              !request.httpShouldHandleCookies else {
            client?.urlProtocol(self, didFailWithError: ServiceFailure.invalidInput)
            return
        }
        let status: Int
        let data: Data
        switch (url.path, url.query) {
        case ("/arch/index.json", nil):
            status = 200
            data = Data(#"{"media":[],"last_msg_id":17}"#.utf8)
        case ("/arch/delta", "since=12"):
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        case ("/arch/delta", "since=17"), ("/thumb/8", "w=416"), ("/photo/8", nil):
            status = 403
            data = Data()
        case ("/stream/8", nil) where request.value(forHTTPHeaderField: "Range") == "bytes=0-0":
            status = 403
            data = Data()
        case ("/arch/delta", "since=35"):
            status = 200
            data = Data("{}".utf8)
        default:
            status = 400
            data = Data()
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                             headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: ServiceFailure.network)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !data.isEmpty { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
private final class Rejections {
    var clients: [UUID] = []
}

final class ClientTests: XCTestCase {
    @MainActor
    func testCookieEndpointsAndAccessRejection() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OfflineProtocol.self]
        let rejected = Rejections()
        let client = try ArchiveClient(credential: UUID().uuidString, configuration: configuration) {
            rejected.clients.append($0)
        }
        let packet = try await client.fetch(since: nil)
        XCTAssertEqual(packet.lastMessageID, 17)
        do {
            _ = try await client.fetch(since: packet.lastMessageID)
            XCTFail("Expected forbidden delta")
        } catch {
            XCTAssertEqual(error as? ServiceFailure, .forbidden)
        }
        for source in [ImageSource.thumbnail(8, .medium), .photo(8)] {
            do {
                _ = try await client.imageData(source)
                XCTFail("Expected forbidden image")
            } catch {
                XCTAssertEqual(error as? ServiceFailure, .forbidden)
            }
        }
        await client.checkPlaybackAccess(8)
        XCTAssertEqual(rejected.clients, Array(repeating: client.id, count: 4))
        do {
            _ = try await client.fetch(since: 35)
            XCTFail("Expected a format error")
        } catch {
            XCTAssertEqual(error as? ServiceFailure, .format)
        }
    }

    func testInvalidInputDoesNotStartRequest() {
        for input in ["", " ", "\r\n", ";"] {
            XCTAssertThrowsError(try ArchiveClient(credential: input) { _ in }) {
                XCTAssertEqual($0 as? ServiceFailure, .invalidInput)
            }
        }
    }

    @MainActor
    func testOfflineCacheRequiresPreviousLoginAndKeepsUnreadState() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = LocalFiles(directory: directory)
        try files.saveArchive(Fixtures.archive())
        let packet = try Fixtures.packet("""
        {"social":{
          "follows":[{"topic_id":1,"created":10}],
          "messages":[{"id":1,"topic_id":1,"mine":false,"read":false,"created":11,"text":"Hello"}],
          "notifications":[{"id":2,"kind":"system","text":"Welcome","created":12,"read":false}]
        }}
        """)
        _ = try files.social(importing: packet.social)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OfflineProtocol.self]
        let client = try ArchiveClient(credential: UUID().uuidString, configuration: configuration) { _ in
            XCTFail("Offline errors must not sign the user out")
        }
        let freshLogin = WorldStore(client: client, files: files)
        await freshLogin.refresh(requireOnline: true)
        XCTAssertEqual(freshLogin.failure, .network)
        XCTAssertEqual(freshLogin.ready, false)
        XCTAssertTrue(freshLogin.catalog.posts.isEmpty)
        XCTAssertTrue(freshLogin.social.messages.isEmpty)
        XCTAssertEqual(freshLogin.unread, 0)

        let restored = WorldStore(client: client, files: files)
        await restored.refresh()
        XCTAssertTrue(restored.ready)
        XCTAssertEqual(restored.failure, .network)
        XCTAssertEqual(restored.catalog.posts.count, 3)
        XCTAssertEqual(restored.unread, 3)
        XCTAssertEqual(restored.inbox.unread, restored.unread)
        XCTAssertEqual(restored.inbox.notificationUnread, 2)
        restored.change { $0.markConversationRead(1) }
        XCTAssertEqual(restored.unread, 2)
        XCTAssertEqual(restored.inbox.notificationUnread, restored.unread)
        let catalog = restored.catalog
        restored.change { $0.markAllRead(in: catalog) }
        XCTAssertEqual(restored.unread, 0)

        let nextLaunch = WorldStore(client: client, files: files)
        await nextLaunch.refresh()
        XCTAssertTrue(nextLaunch.ready)
        XCTAssertEqual(nextLaunch.unread, 0)
        XCTAssertEqual(nextLaunch.social.conversations.first?.unread, 0)
    }
}
