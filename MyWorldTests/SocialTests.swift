import XCTest
@testable import MyWorld

final class SocialTests: XCTestCase {
    private func socialSeed() throws -> SocialSeed {
        let packet = try Fixtures.packet("""
        {"social":{
          "likes":[{"msg_id":6,"created":1}],"favorites":[{"msg_id":7,"created":2}],
          "follows":[{"topic_id":1,"created":3}],"history":[{"msg_id":6,"played_at":4,"cnt":3}],
          "comments":[{"id":1,"group_key":"m7","text":"Hello","created":4}],
          "messages":[{"id":"a","topic_id":2,"text":"A","created":20,"mine":1,"read":0},
                      {"id":"b","topic_id":2,"text":"B","created":10,"mine":false,"read":false},
                      {"id":"c","topic_id":1,"text":"C","created":21,"mine":0,"read":1}],
          "notifications":[{"id":42,"kind":"system","text":"Welcome","created":1,"read":0}],
          "custom_titles":{"m7":"Sky"},"profile":{"name":"Sample","bio":"Bio"}
        }}
        """)
        return try XCTUnwrap(packet.social)
    }

    func testImportOnceEvenWhenUserClearsEverything() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalFiles(directory: root)
        let seed = try socialSeed()
        var first = try files.social(importing: seed)
        XCTAssertEqual(first.profile.name, "Sample")
        XCTAssertEqual(first.history[6]?.count, 3)
        XCTAssertEqual(first.customTitles["m7"], "Sky")
        first.toggleLike(6)
        first.toggleFavorite(7)
        first.toggleFollow(1)
        XCTAssertTrue(first.likes.isEmpty && first.favorites.isEmpty && first.follows.isEmpty)
        first.recordPlay(6)
        XCTAssertEqual(first.history[6]?.count, 4)
        try files.saveSocial(first)
        XCTAssertEqual(try files.social().history[6]?.count, 4)
        try files.saveSocial(SocialState())
        let last = try files.social(importing: seed)
        XCTAssertTrue(last.likes.isEmpty && last.messages.isEmpty && last.history.isEmpty)
        XCTAssertEqual(last.profile.name, "Lang")
    }

    func testArchiveRoundTripKeepsTombstonesAndWatermark() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalFiles(directory: root)
        var initial = try Fixtures.archive()
        initial.merge(try Fixtures.packet(#"{"deleted":[7],"last_scanned_id":41}"#))
        try files.saveArchive(initial)
        var cached = try XCTUnwrap(files.readArchive())
        cached.merge(try Fixtures.packet(#"{"rows":[{"msg_id":7,"topic_id":2}]}"#))
        XCTAssertNil(cached.media[7])
        XCTAssertEqual(cached.since, 41)
        XCTAssertEqual(cached.media[6]?.groupedID, "9876543210987654321")
        XCTAssertEqual(cached.media[6]?.hasThumb, true)
    }

    func testCommentOrderDeleteAndCounts() throws {
        var state = SocialState(seed: try socialSeed())
        state.addComment("  ", to: "m7")
        state.addComment("later", to: "m7")
        state.toggleCommentLike("1")
        XCTAssertEqual(state.comments(for: "m7", order: .newest).first?.text, "later")
        XCTAssertEqual(state.comments(for: "m7", order: .oldest).first?.text, "Hello")
        let hot = try XCTUnwrap(state.comments(for: "m7", order: .hottest).first)
        XCTAssertEqual(hot.id, "1")
        state.deleteComment(hot)
        XCTAssertTrue(state.likedComments.isEmpty)
        let catalog = Catalog(try Fixtures.archive())
        XCTAssertEqual(catalog.postsByKey["m7"]?.applying(state).commentCount, 1)
    }

    func testConversationOrderingAndUnread() throws {
        var state = SocialState(seed: try socialSeed())
        XCTAssertEqual(state.conversations.map(\.id), [1, 2])
        XCTAssertEqual(state.conversations.map(\.unread), [0, 1])
        XCTAssertEqual(state.messages[2]?.last?.text, "A")
        state.markConversationRead(2)
        state.send(" Test ", to: 2)
        state.send("  ", to: 2)
        XCTAssertEqual(state.messages[2]?.count, 3)
        XCTAssertEqual(state.conversations.first?.last.text, "Test")
        XCTAssertEqual(state.conversations.first?.unread, 0)
        XCTAssertEqual(state.messages[2]?.allSatisfy(\.read), true)
    }

    func testNoticesStayReadUntilNextPost() throws {
        var state = SocialState(seed: try socialSeed())
        var archive = try Fixtures.archive()
        let notices = state.notifications(in: Catalog(archive))
        XCTAssertEqual(notices.map(\.kind), ["post", "system"])
        state.markRead(notices)
        let data = try JSONEncoder().encode(state)
        state = try JSONDecoder().decode(SocialState.self, from: data)
        XCTAssertTrue(state.notifications(in: Catalog(archive)).allSatisfy(\.read))
        archive.merge(try Fixtures.packet(#"{"rows":[{"msg_id":15,"topic_id":1,"date":19}]}"#))
        let next = state.notifications(in: Catalog(archive))
        XCTAssertEqual(next.count, 2)
        XCTAssertEqual(next.first?.groupKey, "m15")
        XCTAssertEqual(next.filter { !$0.read }.count, 1)
        state.toggleFollow(1)
        XCTAssertEqual(state.notifications(in: Catalog(archive)).count, 1)
    }

    func testNotificationLimit() {
        var state = SocialState()
        state.localNotices = (1...50).map {
            Notice(id: String($0), kind: "system", topicID: nil, groupKey: nil, text: "",
                   created: $0, read: false)
        }
        let visible = state.notifications(in: Catalog())
        XCTAssertEqual(visible.count, 40)
        XCTAssertEqual(visible.last?.created, 11)
        state.markAllRead(in: Catalog())
        XCTAssertTrue(state.localNotices.allSatisfy(\.read))
    }
}
