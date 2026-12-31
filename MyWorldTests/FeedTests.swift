import XCTest
@testable import MyWorld

final class FeedTests: XCTestCase {
    func testSearchIgnoresBlankInputAndOpensTheMatchedItem() throws {
        let catalog = Catalog(try Fixtures.archive())
        var social = SocialState()
        let album = try XCTUnwrap(catalog.posts.first)
        for blank in ["", " \t\n", "　"] {
            XCTAssertTrue(catalog.searchUsers(blank, social: social).isEmpty)
            XCTAssertNil(album.matchingMedia(blank))
        }
        XCTAssertTrue(catalog.searchUsers("no match", social: social).isEmpty)
        XCTAssertTrue(catalog.feed(FeedQuery(q: "no match"), social: social).posts.isEmpty)
        let second = SearchHit(post: album, query: "  HiDDen NOTE ")
        XCTAssertEqual(second.match?.id, 8)
        XCTAssertEqual(second.route, .playback(album.id, 8))
        social.setTitle("Cloudy", for: album.id)
        let titled = try XCTUnwrap(catalog.feed(FeedQuery(q: "clOuDy"), social: social).posts.first)
        XCTAssertEqual(SearchHit(post: titled, query: "clOuDy").route, .post(album.id))
        XCTAssertEqual(catalog.searchUsers("  aLpHa ", social: social).map(\.id), [1])
        XCTAssertEqual(catalog.accounts(social: social).count, 3)
    }

    func testInlinePlayerOwnsOneVideoAndIgnoresLateDisappearance() throws {
        let items = try Fixtures.packet("""
        {"rows":[{"msg_id":10,"topic_id":1,"kind":"video","width":900,"height":1600},
                 {"msg_id":20,"topic_id":2,"kind":"video","width":1600,"height":900},
                 {"msg_id":30,"topic_id":2,"kind":"image"}]}
        """).rows
        var playback = InlinePlayback()
        XCTAssertNil(playback.mediaID)
        playback.play(items[0])
        XCTAssertEqual(playback.mediaID, 10)
        playback.play(items[1])
        playback.stop(ifPlaying: 10)
        XCTAssertEqual(playback.mediaID, 20)
        playback.stop(ifPlaying: 20)
        XCTAssertNil(playback.mediaID)
        playback.play(items[2])
        XCTAssertNil(playback.mediaID)
        playback.play(items[0])
        playback.stop()
        XCTAssertNil(playback.mediaID)
        XCTAssertEqual(TimelinePreview(media: items[0]).ratio, CGFloat(2) / 3)
        XCTAssertEqual(TimelinePreview(media: items[1]).ratio, CGFloat(16) / 9)
    }

    func testAccountPaginationKeepsBothLayoutsScopedToTheSameTopic() throws {
        let rows = (1...130).map { id in
            #"{"msg_id":\#(id),"topic_id":\#(id % 2 + 1),"date":\#(id)}"#
        }.joined(separator: ",")
        var archive = Archive()
        archive.merge(try Fixtures.packet("{\"rows\":[\(rows)]}"))
        let catalog = Catalog(archive)
        let social = SocialState()
        let query = FeedQuery(topic: 1)
        let grid = catalog.feed(query, social: social, limit: 60)
        let feed = catalog.refreshedFeed(query, social: social, previousKeys: grid.posts.map(\.id))
        XCTAssertEqual(grid.posts.map(\.id), feed.posts.map(\.id))
        let last = catalog.feed(query, social: social, after: feed.nextCursor)
        let keys = Set((feed.posts + last.posts).map(\.id))
        XCTAssertEqual(keys.count, 65)
        XCTAssertTrue((feed.posts + last.posts).allSatisfy { $0.topicID == 1 })
        let other = catalog.feed(FeedQuery(topic: 2), social: social)
        XCTAssertTrue(other.posts.allSatisfy { $0.topicID == 2 && !keys.contains($0.id) })
    }

    func testSearchMatchesAccountsAndEveryAlbumItemWithoutDuplicateResults() throws {
        var archive = try Fixtures.archive()
        archive.merge(try Fixtures.packet("""
        {"rows":[{"msg_id":11,"topic_id":2,"title":"Autumn.MOV","caption":"秋日 山野",
                  "kind":"video","date":32,"grouped_id":"abc"},
                 {"msg_id":12,"topic_id":2,"title":"rain.jpg","caption":"山野 细雨",
                  "kind":"image","date":33,"grouped_id":"abc"}]}
        """))
        let catalog = Catalog(archive)
        var social = SocialState()
        social.setTitle("远山", for: "gabc")
        func matching(_ query: String) -> [String] {
            catalog.feed(FeedQuery(q: query), social: social).posts.map(\.id)
        }
        XCTAssertEqual(catalog.searchUsers("  bETA ", social: social).map(\.id), [2])
        XCTAssertEqual(catalog.searchUsers("@TOPIC1", social: social).map(\.id), [1])
        XCTAssertEqual(catalog.searchUsers("missing", social: social).count, 0)
        XCTAssertEqual(matching(" 细雨 "), ["gabc"])
        XCTAssertEqual(matching("山野"), ["gabc"])
        XCTAssertEqual(matching("AUTUMN"), ["gabc"])
        XCTAssertEqual(matching("Rain.Jpg"), ["gabc"])
        XCTAssertEqual(catalog.postsByKey["gabc"]?.matchingMedia("RAIN.jpg")?.id, 12)
        XCTAssertEqual(catalog.postsByKey["gabc"]?.matchingMedia("秋日")?.id, 11)
        XCTAssertNil(catalog.postsByKey["gabc"]?.matchingMedia("missing"))
        XCTAssertEqual(matching("远山"), ["gabc"])
        XCTAssertEqual(matching("beta"), ["gabc", "m7"])
        XCTAssertEqual(matching("missing"), [])
        social.setTitle("", for: "gabc")
        XCTAssertEqual(matching("远山"), [])
        XCTAssertEqual(matching("  "), catalog.posts.map(\.id))
    }

    func testStableCursorAndFilters() throws {
        let catalog = Catalog(try Fixtures.archive())
        var state = SocialState()
        let first = catalog.feed(social: state, limit: 1)
        XCTAssertEqual(first.nextCursor, "18_8")
        let rest = catalog.feed(social: state, after: first.nextCursor)
        XCTAssertEqual(rest.posts.map(\.id), ["m7", "m9"])
        XCTAssertNil(rest.nextCursor)
        func results(_ query: FeedQuery) -> [Int] {
            catalog.feed(query, social: state).posts.map(\.messageID)
        }
        XCTAssertEqual(results(FeedQuery(topic: 1)), [6, 9])
        XCTAssertEqual(results(FeedQuery(topics: [])), [])
        XCTAssertEqual(results(FeedQuery(topics: [2])), [7])
        XCTAssertEqual(results(FeedQuery(type: .video)), [6])
        XCTAssertEqual(results(FeedQuery(type: .image)), [6, 7])
        XCTAssertEqual(results(FeedQuery(type: .audio, q: "alPHA")), [9])
        XCTAssertEqual(results(FeedQuery(q: "hidDEN")), [6])
        state.setTitle("  New Title  ", for: "m7")
        XCTAssertEqual(results(FeedQuery(q: "title")), [7])
        XCTAssertEqual(results(FeedQuery(q: "garDEN")), [7])
        XCTAssertEqual(catalog.feed(FeedQuery(topic: 2), social: state).posts.first?.title, "New Title")
        state.setTitle("  ", for: "m7")
        XCTAssertEqual(results(FeedQuery(q: "title")), [])
        XCTAssertEqual(catalog.searchUsers("a", social: state).map(\.id), [1, 2])
    }

    func testDefaultAndMaximumPageSizesAndAccountLimit() throws {
        let rows = (1...131).map { id in
            #"{"msg_id":\#(id),"topic_id":\#(id),"date":10}"#
        }.joined(separator: ",")
        var archive = Archive()
        archive.merge(try Fixtures.packet("{\"items\":[\(rows)]}"))
        let catalog = Catalog(archive)
        let state = SocialState()
        let first = catalog.feed(social: state)
        let second = catalog.feed(social: state, after: first.nextCursor, limit: 101)
        let last = catalog.feed(social: state, after: second.nextCursor)
        XCTAssertEqual([first.posts.count, second.posts.count, last.posts.count], [30, 100, 1])
        XCTAssertEqual((first.posts + second.posts + last.posts).map(\.messageID), Array((1...131).reversed()))
        XCTAssertEqual(catalog.searchUsers("账号", social: state).count, 20)
    }

    func testRefreshPreservesLoadedPagesAcrossInsertionAndDeletion() throws {
        let rows = (1...120).map { id in
            #"{"msg_id":\#(id),"topic_id":1,"date":10}"#
        }.joined(separator: ",")
        var archive = Archive()
        archive.merge(try Fixtures.packet("{\"rows\":[\(rows)]}"))
        let state = SocialState()
        let keys = Catalog(archive).feed(social: state, limit: 60).posts.map(\.id)
        XCTAssertEqual(keys.last, "m61")

        archive.merge(try Fixtures.packet(#"{"rows":[{"msg_id":121,"topic_id":1,"date":11}]}"#))
        let inserted = Catalog(archive).refreshedFeed(FeedQuery(), social: state, previousKeys: keys)
        XCTAssertEqual(inserted.posts.first?.messageID, 121)
        XCTAssertEqual(inserted.posts.count, 90)
        XCTAssertEqual(inserted.posts[60].id, "m61")
        XCTAssertEqual(inserted.nextCursor, "10_32")

        archive.merge(try Fixtures.packet(#"{"deleted":[61]}"#))
        let deleted = Catalog(archive).refreshedFeed(FeedQuery(), social: state, previousKeys: keys)
        XCTAssertEqual(deleted.posts.count, 60)
        XCTAssertEqual(deleted.posts.last?.id, "m62")
        XCTAssertEqual(deleted.nextCursor, "10_62")
    }

    func testWaterfallUsesRealRatiosAndShortestColumn() throws {
        let packet = try Fixtures.packet("""
        {"items":[
          {"msg_id":4,"topic_id":1,"width":1,"height":4},
          {"msg_id":3,"topic_id":1,"width":2,"height":1},
          {"msg_id":2,"topic_id":1,"width":1,"height":1},
          {"msg_id":1,"topic_id":1,"width":0,"height":0}
        ]}
        """)
        var archive = Archive()
        archive.merge(packet)
        let columns = Waterfall.columns(Catalog(archive).posts, count: 3)
        XCTAssertEqual(columns.map { $0.map(\.messageID) }, [[4], [3, 1], [2]])
        XCTAssertEqual(columns[0].first?.cover.ratio, 0.25)
        XCTAssertEqual(columns[1].last?.cover.ratio, 1)
    }

    func testTimelineOnlyCropsVeryTallPreviews() throws {
        let packet = try Fixtures.packet("""
        {"items":[
          {"msg_id":1,"topic_id":1,"width":900,"height":600},
          {"msg_id":2,"topic_id":1,"width":800,"height":1000},
          {"msg_id":3,"topic_id":1,"width":600,"height":3600},
          {"msg_id":4,"topic_id":1,"width":0,"height":0}
        ]}
        """)
        let media = packet.rows
        let landscape = TimelinePreview(media: media[0], imageSize: CGSize(width: 10, height: 10))
        XCTAssertEqual(landscape.ratio, 1.5)
        XCTAssertEqual(landscape.cropped, false)
        XCTAssertEqual(TimelinePreview(media: media[1]).ratio, 0.8)
        let tall = TimelinePreview(media: media[2])
        XCTAssertEqual(tall.ratio, CGFloat(2) / 3)
        XCTAssertTrue(tall.cropped)
        XCTAssertEqual(media[2].ratio, CGFloat(1) / 6)
        XCTAssertEqual(TimelinePreview(media: media[3]).ratio, 1)
        let recovered = TimelinePreview(media: media[3], imageSize: CGSize(width: 120, height: 60))
        XCTAssertEqual(recovered.ratio, 2)
        XCTAssertEqual(recovered.cropped, false)
    }
}
