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
        XCTAssertEqual(first.likes, [6: 1, 7: 2])
        first.toggleLike(6)
        first.toggleLike(7)
        first.toggleFollow(1)
        XCTAssertTrue(first.likes.isEmpty && first.follows.isEmpty)
        first.recordPlay(6)
        XCTAssertEqual(first.history[6]?.count, 4)
        try files.saveSocial(first)
        XCTAssertEqual(try files.social().history[6]?.count, 4)
        try files.saveSocial(SocialState())
        let last = try files.social(importing: seed)
        XCTAssertTrue(last.likes.isEmpty && last.messages.isEmpty && last.history.isEmpty)
        XCTAssertEqual(last.profile.name, "Lang")
    }

    func testSeedUnifiesLegacyReactionsUsingNewestTimestamp() throws {
        let packet = try Fixtures.packet("""
        {"social":{
          "likes":[{"msg_id":1,"created":8},{"msg_id":2,"created":6},{"msg_id":1,"created":3}],
          "favorites":[{"msg_id":1,"created":2},{"msg_id":2,"created":7},{"msg_id":3,"created":4}]
        }}
        """)
        let state = SocialState(seed: packet.social)
        XCTAssertEqual(state.likes, [1: 8, 2: 7, 3: 4])
    }

    func testExistingLocalReactionsMigrateOnceAndUnlikesSurviveRestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalFiles(directory: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("social.json")
        let previous = """
        {"profile":{"name":"Sample","bio":"Bio"},"likes":{"6":9,"7":2},"favorites":{"6":5,"7":8,"9":7},
         "follows":{"1":3},"history":{"6":{"played_at":50,"cnt":2}},
         "comments":{"m7":[{"id":"a","group_key":"m7","text":"Hello","created":4}]},
         "likedComments":["a"],"messages":{"1":[{"id":"b","topic_id":1,"text":"Hi","created":5}]},
         "localNotices":[{"id":"c","kind":"system","text":"Welcome","created":10,"read":1}],
         "readNotices":["c"],"customTitles":{"m7":"Clouds"}}
        """
        try Data(previous.utf8).write(to: url)
        var state = try files.social(importing: socialSeed())
        XCTAssertEqual(state.likes, [6: 9, 7: 8, 9: 7])
        let migrated = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(!migrated.contains("favorites"))
        XCTAssertEqual(try files.social().likes, state.likes)
        state.toggleLike(7)
        try files.saveSocial(state)
        let restored = try files.social(importing: socialSeed())
        XCTAssertEqual(restored.likes, [6: 9, 9: 7])
        XCTAssertEqual(restored.profile.name, "Sample")
        XCTAssertEqual(restored.history[6]?.count, 2)
        XCTAssertEqual(restored.comments["m7"]?.first?.text, "Hello")
        XCTAssertEqual(restored.likedComments, ["a"])
        XCTAssertEqual(restored.follows, [1: 3])
        XCTAssertEqual(restored.messages[1]?.first?.text, "Hi")
        XCTAssertEqual(restored.localNotices.first?.read, true)
        XCTAssertEqual(restored.readNotices, ["c"])
        XCTAssertEqual(restored.customTitles["m7"], "Clouds")
    }

    func testMalformedLegacyReactionsDoNotOverwriteTheLocalFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalFiles(directory: root)
        try files.saveSocial(SocialState())
        let url = root.appendingPathComponent("social.json")
        var json = try String(contentsOf: url, encoding: .utf8)
        json.removeLast()
        json += #","favorites":{"7":"invalid"}}"#
        let damaged = Data(json.utf8)
        try damaged.write(to: url)
        XCTAssertThrowsError(try files.social(importing: socialSeed())) { error in
            XCTAssertEqual(error as? ServiceFailure, .storage)
        }
        XCTAssertEqual(try Data(contentsOf: url), damaged)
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

    func testCommentOrderToggleUsesLocalLikesThenNewestFirst() throws {
        var state = SocialState(seed: try socialSeed())
        state.addComment("Later", to: "m7")
        state.toggleCommentLike("1")
        var order = CommentOrder.hottest
        XCTAssertEqual(order.rawValue, "为你精选")
        XCTAssertEqual(state.comments(for: "m7", order: order).map(\.text), ["Hello", "Later"])
        order = order.toggled
        XCTAssertEqual(order.rawValue, "最新")
        XCTAssertEqual(state.comments(for: "m7", order: order).map(\.text), ["Later", "Hello"])
        order = order.toggled
        XCTAssertEqual(order, .hottest)
        state.toggleCommentLike("1")
        XCTAssertEqual(state.comments(for: "m7", order: order).map(\.text), ["Later", "Hello"])
    }

    func testQuickReactionsSendOneCommentEachAndResetTheDraft() throws {
        var state = SocialState()
        var draft = CommentDraft()
        XCTAssertEqual(CommentDraft.reactions, ["❤️", "🙌", "🔥", "👏", "🥲", "😍", "😮", "😂"])
        for emoji in CommentDraft.reactions {
            draft.text = "unsent"
            draft.send(to: "m7", reaction: emoji, in: &state)
            XCTAssertTrue(!draft.canSend)
            XCTAssertEqual(draft.text, "")
            XCTAssertEqual(draft.order, .newest)
            XCTAssertEqual(draft.sentID, state.comments["m7"]?.last?.id)
            XCTAssertEqual(state.comments(for: "m7", order: draft.order).first?.text, emoji)
        }
        draft.send(to: "m7", reaction: "invalid", in: &state)
        let saved = try XCTUnwrap(state.comments["m7"])
        XCTAssertEqual(saved.map(\.text), CommentDraft.reactions)
        XCTAssertEqual(Set(saved.map(\.id)).count, 8)
        XCTAssertEqual(state.comments.keys.count, 1)
    }

    func testScrollTargetIsSentCommentEvenWhenAnImportedDateIsAhead() throws {
        let packet = try Fixtures.packet("""
        {"social":{"comments":[{"id":"imported","group_key":"m7","text":"Later","created":4102444800}]}}
        """)
        var state = SocialState(seed: packet.social)
        var draft = CommentDraft()
        draft.text = "Current"
        draft.send(to: "m7", in: &state)
        let sent = try XCTUnwrap(draft.sentID)
        let sorted = state.comments(for: "m7", order: draft.order)
        XCTAssertEqual(sorted.map(\.id), ["imported", sent])
        XCTAssertEqual(sorted.first { $0.id == sent }?.text, "Current")
        draft.send(to: "m7", in: &state)
        XCTAssertEqual(draft.sentID, sent)
        draft.send(to: "m7", reaction: "🔥", in: &state)
        XCTAssertTrue(draft.sentID != sent)
        XCTAssertEqual(state.comments["m7"]?.last?.id, draft.sentID)
    }

    func testCommentDraftRejectsWhitespaceAndPersistsReplyOnTheSamePost() throws {
        var state = SocialState(seed: try socialSeed())
        let parent = try XCTUnwrap(state.comments["m7"]?.first)
        XCTAssertNil(parent.replyToID)
        var draft = CommentDraft()
        draft.text = "  \n"
        draft.replyTo = parent
        XCTAssertTrue(!draft.canSend)
        draft.send(to: "m7", in: &state)
        XCTAssertEqual(state.comments["m7"]?.count, 1)
        draft.text = "   Reply  "
        XCTAssertTrue(draft.canSend)
        draft.send(to: "m7", in: &state)
        XCTAssertNil(draft.replyTo)
        XCTAssertTrue(draft.text.isEmpty)
        let restored = try JSONDecoder().decode(SocialState.self, from: JSONEncoder().encode(state))
        let reply = try XCTUnwrap(restored.comments(for: "m7", order: draft.order).first)
        XCTAssertEqual(reply.text, "Reply")
        XCTAssertEqual(reply.replyToID, parent.id)
        state.addComment("Elsewhere", to: "m8", replyingTo: parent)
        XCTAssertNil(state.comments["m8"]?.first?.replyToID)
        state.deleteComment(parent)
        XCTAssertEqual(state.comments["m7"]?.map(\.text), ["Reply"])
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

    func testInboxTotalsKeepNotificationsAndOtherConversationsUnread() throws {
        var state = SocialState(seed: try socialSeed())
        let catalog = Catalog(try Fixtures.archive())
        state.messages[1, default: []].append(DirectMessage(id: "incoming", topicID: 1, text: "Sample",
                                                            mine: false, created: 30, read: false))
        func inbox() -> Inbox {
            Inbox(notifications: state.notifications(in: catalog), conversations: state.conversations)
        }
        XCTAssertEqual(inbox().notificationUnread, 2)
        XCTAssertEqual(inbox().unread, 4)
        XCTAssertEqual(DiscoverHeader(inbox: inbox()).unread, 4)
        state.markConversationRead(2)
        state.markConversationRead(2)
        XCTAssertEqual(inbox().conversations.map(\.unread), [1, 0])
        XCTAssertEqual(inbox().unread, 3)
        XCTAssertEqual(DiscoverHeader(inbox: inbox()).unread, 3)
        state.markAllRead(in: catalog)
        XCTAssertEqual(inbox().notificationUnread, 0)
        XCTAssertEqual(inbox().unread, 1)
        XCTAssertEqual(DiscoverHeader(inbox: inbox()).unread, 1)
        state.markConversationRead(1)
        XCTAssertEqual(inbox().unread, 0)
        XCTAssertEqual(DiscoverHeader(inbox: inbox()).unread, 0)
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

    func testCategoryReadDoesNotClearOtherNotificationsOrMessages() throws {
        var state = SocialState(seed: try socialSeed())
        let catalog = Catalog(try Fixtures.archive())
        state.localNotices.append(Notice(id: "reply", kind: "reply", topicID: 2, groupKey: "m7",
                                         text: "Sample", created: 30, read: false))
        let notices = state.notifications(in: catalog)
        XCTAssertEqual(notices.map(\.category), [.interactions, .posts, .system])
        state.markRead(notices.filter { $0.category == .posts })
        state = try JSONDecoder().decode(SocialState.self, from: JSONEncoder().encode(state))
        let remaining = state.notifications(in: catalog).filter { !$0.read }
        XCTAssertEqual(remaining.map(\.category), [.interactions, .system])
        state.markRead(remaining.filter { $0.category == .interactions })
        XCTAssertEqual(state.notifications(in: catalog).filter { !$0.read }.map(\.id), ["42"])
        state.markAllRead(in: catalog)
        XCTAssertTrue(state.notifications(in: catalog).allSatisfy(\.read))
        XCTAssertEqual(state.conversations.map(\.unread), [0, 1])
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
