import AVFoundation
import UIKit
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
        XCTAssertEqual(MediaLayout.previewRatio(for: items[0]), CGFloat(9) / 16)
        XCTAssertEqual(MediaLayout.previewRatio(for: items[1]), CGFloat(16) / 9)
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

    func testSingleMediaUsesOriginalRatioEvenForVeryTallPreviews() throws {
        let packet = try Fixtures.packet("""
        {"items":[
          {"msg_id":1,"topic_id":1,"width":900,"height":600},
          {"msg_id":2,"topic_id":1,"width":800,"height":1000},
          {"msg_id":3,"topic_id":1,"width":600,"height":3600},
          {"msg_id":4,"topic_id":1,"width":0,"height":0}
        ]}
        """)
        let media = packet.rows
        let square = CGSize(width: 10, height: 10)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[0], imageSize: square), 1.5)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[1]), 0.8)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[2]), CGFloat(1) / 6)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[3]), 1)
        let decoded = CGSize(width: 120, height: 60)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[3], imageSize: decoded), 2)
        XCTAssertEqual(MediaLayout.previewRatio(for: media[3], imageSize: .zero), 1)
    }

    func testAlbumGridOnlyCreatesRealCellsAndCapsAtNine() {
        let rows: [[Int]] = [[], [1], [2], [3], [3, 1], [3, 2], [3, 3], [3, 3, 1],
                             [3, 3, 2], [3, 3, 3], [3, 3, 3]]
        XCTAssertEqual(AlbumGridLayout.columns, 3)
        XCTAssertEqual(AlbumGridLayout.spacing, 2)
        for count in rows.indices {
            let grid = AlbumGridLayout(count: count)
            let indices = (0..<grid.rowCount).map { grid.indices(inRow: $0) }
            XCTAssertEqual(indices.map(\.count), rows[count])
            XCTAssertEqual(indices.flatMap { $0 }, Array(0..<min(count, 9)))
            XCTAssertTrue(grid.indices(inRow: grid.rowCount).isEmpty)
            XCTAssertTrue(grid.indices(inRow: -1).isEmpty)
            XCTAssertEqual(grid.visibleCount, min(count, 9))
        }
        XCTAssertEqual(AlbumGridLayout(count: -1).rowCount, 0)
    }

    func testAlbumOverflowOnlyAppearsOnNinthMedia() {
        for count in [2, 8, 9, 10, 15, 128] {
            let layout = AlbumGridLayout(count: count)
            for index in 0..<layout.visibleCount {
                XCTAssertEqual(layout.extraCount(at: index), index == 8 ? max(0, count - 9) : 0)
            }
            XCTAssertEqual(layout.visibleCount + layout.overflow, count)
        }
    }

    func testEveryVisibleGridCellOpensItsOwnMediaInOriginalOrder() throws {
        let ids = [41, 6, 80, 2, 57, 8, 32, 13, 5, 76, 1, 12, 11, 10, 9]
        let examples: [(Int, [Int])] = [(2, [2]), (4, [3, 1]), (5, [3, 2]), (8, [3, 3, 2]),
                                        (9, [3, 3, 3]), (10, [3, 3, 3]), (15, [3, 3, 3])]
        for (count, rows) in examples {
            let items = ids.prefix(count).map { id in
                let kind = id == 6 || id == 5 ? "video" : "image"
                return #"{"msg_id":\#(id),"topic_id":1,"grouped_id":"set","kind":"\#(kind)","duration":66}"#
            }.joined(separator: ",")
            var archive = Archive()
            archive.merge(try Fixtures.packet("{\"media\":[\(items)]}"))
            let post = try XCTUnwrap(Catalog(archive).posts.first)
            let grid = AlbumGridLayout(count: post.count)
            let tiles = AlbumTile.tiles(for: post)
            XCTAssertEqual((0..<grid.rowCount).map { grid.indices(inRow: $0).count }, rows)
            XCTAssertEqual(tiles.map(\.id), Array(ids.prefix(min(count, 9))))
            for (index, tile) in tiles.enumerated() {
                XCTAssertEqual(tile.route, .playback(post.id, ids[index]))
                XCTAssertEqual(tile.extra, index == 8 ? count - 9 : 0)
                XCTAssertEqual(post.media(withID: tile.id).id, ids[index])
                XCTAssertEqual(CommentTarget(post: post, selectedID: tile.id).media.id, ids[index])
                if index == 1 || index == 8 {
                    XCTAssertEqual(tile.media.kind, .video)
                    XCTAssertEqual(tile.media.duration.playbackTime, "1:06")
                }
            }
            XCTAssertEqual(post.items.map(\.id), Array(ids.prefix(count)))
        }
    }

    func testAspectFitKeepsWholeLandscapePortraitAndSquareInBounds() {
        let viewport = CGSize(width: 360, height: 800)
        XCTAssertEqual(MediaLayout.aspectFit(CGSize(width: 1920, height: 1080), in: viewport),
                       CGSize(width: 360, height: 202.5))
        XCTAssertEqual(MediaLayout.aspectFit(CGSize(width: 600, height: 2400), in: viewport),
                       CGSize(width: 200, height: 800))
        XCTAssertEqual(MediaLayout.aspectFit(CGSize(width: 40, height: 40), in: viewport),
                       CGSize(width: 360, height: 360))
        XCTAssertEqual(MediaLayout.aspectFit(viewport, in: viewport), viewport)
        XCTAssertEqual(MediaLayout.aspectFit(.zero, in: viewport), .zero)
        XCTAssertEqual(MediaLayout.aspectFit(viewport, in: .zero), .zero)
        XCTAssertEqual(MediaLayout.aspectFit(CGSize(width: -1, height: 1), in: viewport), .zero)
    }

    func testHomeForegroundRespectsBothBarsAndPreservesImageAndVideoRatios() {
        let viewport = CGSize(width: 390, height: 844)
        let bars = HomeInsets(top: 59, bottom: 83, leading: 0, trailing: 0)
        let sources = [CGSize(width: 4032, height: 3024), CGSize(width: 1200, height: 8000),
                       CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 2400)]
        for source in sources {
            let frame = MediaLayout.foreground(source, in: viewport, insets: bars)
            XCTAssertTrue(frame.minY >= bars.top - 0.001)
            XCTAssertTrue(frame.maxY <= viewport.height - bars.bottom + 0.001)
            XCTAssertTrue(frame.minX >= -0.001 && frame.maxX <= viewport.width + 0.001)
            XCTAssertEqual(frame.width / frame.height, source.width / source.height, accuracy: 0.001)
            XCTAssertEqual(frame.midX, 195, accuracy: 0.001)
            XCTAssertEqual(frame.midY, 410, accuracy: 0.001)
            XCTAssertTrue(abs(frame.width - 390) < 0.001 || abs(frame.height - 702) < 0.001)
        }
        let waiting = MediaLayout.foreground(nil, in: viewport, insets: bars)
        XCTAssertEqual(waiting, CGRect(x: 0, y: 59, width: 390, height: 702))
        XCTAssertEqual(MediaLayout.foreground(viewport, in: viewport, insets: nil).size, viewport)
    }

    func testCommentCardKeepsTheSelectedAlbumItemAndFallsBackToCover() throws {
        let catalog = Catalog(try Fixtures.archive())
        let album = try XCTUnwrap(catalog.posts.first)
        XCTAssertEqual(CommentTarget(post: album, selectedID: 8).media.id, 8)
        XCTAssertEqual(CommentTarget(post: album, selectedID: 8).imageSource, .photo(8))
        XCTAssertEqual(CommentTarget(post: album, selectedID: 8, previewWidth: .medium).imageSource,
                       .thumbnail(8, .medium))
        let single = try XCTUnwrap(catalog.postsByKey["m7"])
        XCTAssertEqual(CommentTarget(post: single, previewWidth: .large).imageSource, .thumbnail(7, .large))
        XCTAssertEqual(CommentTarget(post: album).media.id, album.messageID)
        XCTAssertEqual(CommentTarget(post: album, selectedID: -1).media.id, album.messageID)
    }

    @MainActor
    func testCommentPresentationSharesPlayerAndLateDetachCannotClearNextVideo() async throws {
        let catalog = Catalog(try Fixtures.archive())
        let album = try XCTUnwrap(catalog.posts.first)
        let first = AVPlayer()
        let next = AVPlayer()
        let video = VideoSource()
        let comments = CommentPresentation()
        video.attach(first, for: album.messageID)
        comments.show(album, selectedID: album.messageID, video: video)
        XCTAssertTrue(comments.target?.video?.display(for: album.messageID)?.player === first)
        comments.dismiss()
        XCTAssertNil(comments.target)
        XCTAssertTrue(video.display(for: album.messageID)?.player === first)
        video.attach(next, for: 12)
        video.detach(first)
        XCTAssertNil(video.display(for: album.messageID))
        XCTAssertTrue(video.display(for: 12)?.player === next)
        video.detach(next)
        XCTAssertNil(video.display(for: 12))
    }

    @MainActor
    func testCommentCardBorrowsOneVideoLayerAndReturnsItToTheLiveHost() async throws {
        let source = VideoSource()
        let player = AVPlayer()
        source.attach(player, for: 17)
        let display = try XCTUnwrap(source.display(for: 17))
        let original = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 780))
        let card = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 320))
        display.mount(in: original, isCard: false)
        let surface = try XCTUnwrap(original.subviews.first)
        let layer = try XCTUnwrap(surface.layer as? AVPlayerLayer)
        XCTAssertEqual(layer.videoGravity, .resizeAspect)
        for _ in 0..<4 {
            display.mount(in: card, isCard: true)
            source.attach(player, for: 17)
            display.mount(in: original, isCard: false)
            XCTAssertTrue(original.subviews.isEmpty)
            XCTAssertTrue(card.subviews.first === surface)
            XCTAssertTrue(layer.player === player)
            XCTAssertEqual(surface.frame, card.bounds)
            display.unmount(from: card)
            XCTAssertTrue(original.subviews.first === surface)
            XCTAssertEqual(surface.frame, original.bounds)
            XCTAssertTrue(source.display(for: 17) === display)
        }
        display.unmount(from: original)
        XCTAssertNil(surface.superview)
    }

    func testCommentLayoutReservesMediaAndInputSpaceWithKeyboard() {
        let heights: [CGFloat] = [270, 360, 480, 800]
        let ratios: [CGFloat] = [0.5, 1, 1.8]
        for height in heights {
            let screen = CGSize(width: 375, height: height)
            for ratio in ratios {
                let layout = CommentLayout(available: screen, ratio: ratio)
                XCTAssertTrue(layout.panelTop > 0 && layout.panelTop < height / 2)
                XCTAssertTrue(layout.card.width <= screen.width - 23)
                XCTAssertTrue(layout.card.height > 0 && layout.card.height < layout.panelTop)
                XCTAssertEqual(layout.card.width / layout.card.height, ratio, accuracy: 0.001)
                XCTAssertTrue(height - layout.panelTop >= 200)
                let keyboard = CommentLayout(available: screen, ratio: ratio, editing: true)
                XCTAssertEqual(keyboard.panelHeight + keyboard.panelTop, height, accuracy: 0.001)
                XCTAssertTrue(keyboard.card.height > 0 && keyboard.card.height < keyboard.panelTop)
                XCTAssertTrue(keyboard.panelHeight >= 152)
                XCTAssertEqual(keyboard.compact, height <= 360)
                if height >= 304 {
                    XCTAssertEqual(keyboard.panelTop, height / 2)
                }
            }
        }
    }

    func testDiscoverSearchAndBellRemainAvailableWithEmptyLibraryAndUnreadInbox() {
        let empty = DiscoverHeader(inbox: Inbox(notifications: [], conversations: []))
        XCTAssertEqual(empty.placeholder, "搜索账号、作品")
        XCTAssertEqual(empty.searchRoute, .search)
        XCTAssertEqual(empty.notificationRoute, .notices)
        XCTAssertEqual(empty.unread, 0)
        let notice = Notice(id: "n", kind: "system", topicID: nil, groupKey: nil,
                            text: "", created: 1, read: false)
        let message = DirectMessage(id: "d", topicID: 1, text: "", mine: false, created: 1, read: false)
        let conversation = Conversation(id: 1, last: message, unread: 2)
        let inbox = Inbox(notifications: [notice], conversations: [conversation])
        XCTAssertEqual(DiscoverHeader(inbox: inbox).unread, inbox.unread)
        XCTAssertEqual(DiscoverHeader(inbox: inbox).unread, 3)
    }
}
