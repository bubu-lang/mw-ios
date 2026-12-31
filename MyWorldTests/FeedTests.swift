import XCTest
@testable import MyWorld

final class FeedTests: XCTestCase {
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
        XCTAssertEqual(catalog.searchUsers("", social: state).count, 20)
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
}
