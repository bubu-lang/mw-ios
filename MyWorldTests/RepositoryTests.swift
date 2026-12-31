import XCTest
@testable import MyWorld

private actor StubArchive: ArchiveFetching {
    private var packets: [String]
    private(set) var requests: [Int?] = []

    init(_ packets: [String]) { self.packets = packets }

    func fetch(since: Int?) async throws -> ArchivePacket {
        requests.append(since)
        guard !packets.isEmpty else { throw ServiceFailure.network }
        return try Fixtures.packet(packets.removeFirst())
    }
}

final class RepositoryTests: XCTestCase {
    func testColdStartDeltaAndOfflineRelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = LocalFiles(directory: directory)
        let server = StubArchive([
            """
            {"media":[{"msg_id":11,"topic_id":1}],"last_msg_id":19,
             "social":{"favorites":[{"msg_id":11,"created":1}]}}
            """,
            """
            {"rows":[{"msg_id":27,"topic_id":1}],"last_scanned_id":35,"deleted":[11]}
            """
        ])
        let first = ArchiveRepository(files: files)
        let seed = try await first.bootstrap(using: server)
        XCTAssertEqual(seed.cached, false)
        XCTAssertEqual(seed.social.favorites[11], 1)
        var changed = seed.social
        changed.toggleFavorite(11)
        changed.profile.name = "Changed"
        try files.saveSocial(changed)
        let merged = try await first.update(using: server)
        XCTAssertEqual(merged.posts.map(\.messageID), [27])

        let relaunched = ArchiveRepository(files: files)
        let cached = try await relaunched.bootstrap(using: server)
        XCTAssertTrue(cached.cached)
        XCTAssertTrue(cached.social.favorites.isEmpty)
        XCTAssertEqual(cached.social.profile.name, "Changed")
        XCTAssertEqual(cached.catalog.posts.map(\.messageID), [27])
        do {
            _ = try await relaunched.update(using: server)
            XCTFail("Expected the offline delta request to fail")
        } catch {
            XCTAssertEqual(error as? ServiceFailure, .network)
        }
        let requests = await server.requests
        XCTAssertEqual(requests, [nil, 19, 35])
        XCTAssertEqual(try files.readArchive()?.since, 35)
        XCTAssertEqual(try files.readArchive()?.deleted, [11])
    }

    func testDamagedSocialFileIsNotReplacedBySeed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = LocalFiles(directory: directory)
        try files.saveSocial(SocialState())
        let local = directory.appendingPathComponent("social.json")
        let damaged = Data("{".utf8)
        try damaged.write(to: local)
        XCTAssertThrowsError(try files.social()) { error in
            XCTAssertEqual(error as? ServiceFailure, .storage)
        }
        XCTAssertEqual(try Data(contentsOf: local), damaged)
    }
}
