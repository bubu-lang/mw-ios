import XCTest
@testable import MyWorld

enum Fixtures {
    static func packet(_ json: String) throws -> ArchivePacket {
        try JSONDecoder().decode(ArchivePacket.self, from: Data(json.utf8))
    }

    static func archive() throws -> Archive {
        let packet = try Fixtures.packet("""
        {
          "topics":{"1":"Alpha","2":"Beta","3":"Empty"},
          "media":[
            {"msg_id":6,"topic_id":1,"kind":"video","date":12,"caption":"First",
             "width":720,"height":1280,"size":30,"grouped_id":"9876543210987654321",
             "duration":8.5,"has_thumb":1},
            {"msg_id":8,"topic_id":1,"kind":"image","date":18,"caption":"hidden note",
             "width":800,"height":400,"size":10,"grouped_id":"9876543210987654321"},
            {"msg_id":7,"topic_id":2,"kind":"image","date":18,"caption":"Garden","grouped_id":null},
            {"msg_id":9,"topic_id":1,"mime":"audio/mpeg","date":15,"has_thumb":false}
          ],
          "last_msg_id":12
        }
        """)
        var archive = Archive()
        archive.merge(packet)
        return archive
    }
}

final class ArchiveTests: XCTestCase {
    func testAliasesAndIntegerAlbumIDNeverPassedThroughDouble() throws {
        for alias in ["media", "items", "videos", "rows"] {
            let packet = try Fixtures.packet("""
            {"topics":[{"id":"1","title":"Alpha"}],
             "\(alias)":[{"msg_id":"43","topic_id":"1","grouped_id":9007199254740993,"has_thumb":true}]}
            """)
            XCTAssertEqual(packet.topics[1], "Alpha")
            let item = try XCTUnwrap(packet.rows.first)
            XCTAssertEqual(item.id, 43)
            XCTAssertTrue(item.hasThumb)
            XCTAssertEqual(item.groupKey, "g9007199254740993")
        }
    }

    func testDeletesWinAcrossReplaysAndSubsequentUpdates() throws {
        var archive = try Fixtures.archive()
        let packet = try Fixtures.packet("""
        {"rows":[{"msg_id":13,"topic_id":2},{"msg_id":14,"topic_id":1}],
         "updated":[{"msg_id":7,"topic_id":2},{"msg_id":14,"topic_id":1,"caption":"new"}],
         "deleted":[7,13],"topics":[{"id":1,"title":"Changed"}],
         "last_scanned_id":20,"last_msg_id":14}
        """)
        archive.merge(packet)
        archive.merge(packet)
        archive.merge(try Fixtures.packet("""
        {"rows":[{"msg_id":13,"topic_id":1}],"updated":[{"msg_id":7,"topic_id":2}],
         "last_msg_id":0,"last_scanned_id":0}
        """))
        XCTAssertNil(archive.media[7])
        XCTAssertNil(archive.media[13])
        XCTAssertEqual(archive.media[14]?.caption, "new")
        XCTAssertEqual(archive.media.count, 4)
        XCTAssertEqual(archive.topics[1], "Changed")
        XCTAssertEqual(archive.since, 20)
        XCTAssertEqual(archive.deleted, [7, 13])
    }

    func testAlbumCoverAggregatesUserAndMe() throws {
        let catalog = Catalog(try Fixtures.archive())
        var social = SocialState()
        social.toggleLike(6)
        social.toggleFavorite(6)
        social.toggleFollow(1)
        let post = try XCTUnwrap(catalog.posts.first).applying(social)
        XCTAssertEqual(post.groupKey, "g9876543210987654321")
        XCTAssertEqual(post.messageID, 6)
        XCTAssertEqual(post.date, 18)
        XCTAssertEqual(post.maxMessageID, 8)
        XCTAssertEqual(post.duration, 8.5)
        XCTAssertEqual(post.title, "First")
        XCTAssertEqual(post.size, 40)
        XCTAssertEqual(post.count, 2)
        XCTAssertEqual(post.kinds, [.image, .video])
        XCTAssertTrue(post.hasThumb && post.following && post.fav && post.liked)
        XCTAssertEqual(post.likeCount, 1)
        let user = try XCTUnwrap(catalog.user(1, social: social))
        XCTAssertEqual(user.handle, "topic1")
        XCTAssertEqual(user.coverMessageID, 8)
        XCTAssertEqual(user.posts, 2)
        XCTAssertEqual(user.count, 3)
        XCTAssertEqual([user.videos, user.images, user.audios], [1, 1, 1])
        XCTAssertEqual(user.followers, 1)
        XCTAssertEqual(catalog.users[3]?.posts, 0)
        let me = Me(catalog: catalog, social: social)
        XCTAssertEqual(me.followers, 3)
        XCTAssertEqual(me.posts, 3)
        XCTAssertEqual(me.followingCount, 1)
        XCTAssertEqual(me.likes, 1)
        XCTAssertEqual(me.favorites, 1)
    }

    func testAlbumPreservesFirstSeenOrderThroughUpdates() throws {
        var archive = Archive()
        archive.merge(try Fixtures.packet("""
        {"rows":[{"msg_id":40,"topic_id":1,"grouped_id":"01"},
                 {"msg_id":20,"topic_id":1,"grouped_id":"01"}]}
        """))
        let update = try Fixtures.packet("""
        {"updated":[{"msg_id":40,"topic_id":1,"grouped_id":"01","caption":"changed"}],
         "rows":[{"msg_id":50,"topic_id":1,"grouped_id":"01"}]}
        """)
        archive.merge(update)
        archive.merge(update)
        let post = try XCTUnwrap(Catalog(archive).postsByKey["g01"])
        XCTAssertEqual(post.items.map(\.id), [40, 20, 50])
        XCTAssertEqual(post.messageID, 40)
        XCTAssertEqual(post.maxMessageID, 50)
        XCTAssertEqual(post.title, "changed")
        archive.merge(try Fixtures.packet(#"{"deleted":[40]}"#))
        XCTAssertEqual(Catalog(archive).posts.first?.messageID, 20)
    }

    func testInvalidIDIsNotSilentlyMerged() {
        XCTAssertThrowsError(try Fixtures.packet(#"{"media":[{"topic_id":1}]}"#))
    }
}
