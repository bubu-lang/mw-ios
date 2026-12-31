import Foundation

enum CommentOrder: String {
    case hottest = "为你精选", newest = "最新", oldest = "最早"

    var toggled: CommentOrder { self == .hottest ? .newest : .hottest }
}

struct CommentDraft {
    static let reactions = ["❤️", "🙌", "🔥", "👏", "🥲", "😍", "😮", "😂"]
    var text = ""
    var replyTo: Comment?
    var order = CommentOrder.hottest
    private(set) var sentID: String?
    var canSend: Bool { text.nonEmpty != nil }

    mutating func send(to key: String, reaction: String? = nil, in social: inout SocialState) {
        if let reaction, !Self.reactions.contains(reaction) { return }
        guard let body = reaction ?? text.nonEmpty,
              let id = social.addComment(body, to: key, replyingTo: replyTo) else { return }
        sentID = id
        text = ""
        replyTo = nil
        order = .newest
    }
}

struct SocialState: Codable {
    var profile = Profile()
    var likes: [Int: Int] = [:]
    var follows: [Int: Int] = [:]
    var history: [Int: PlayRecord] = [:]
    var comments: [String: [Comment]] = [:]
    var likedComments: Set<String> = []
    var messages: [Int: [DirectMessage]] = [:]
    var localNotices: [Notice] = []
    var readNotices: Set<String> = []
    var customTitles: [String: String] = [:]
    private(set) var migratedLegacyLikes = false

    // Only current fields are encoded. Old files and initial imports can
    // contain both reactions for one post, so retain the most recent date.
    private enum CodingKeys: String, CodingKey {
        case profile, likes, follows, history, comments, likedComments
        case messages, localNotices, readNotices, customTitles
    }

    // Decode-only key from legacy social.json. LocalFiles immediately saves
    // the merged likes without this key so an unlike survives the next launch.
    private enum LegacyKey: String, CodingKey { case likes = "favorites" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profile = try c.decode(Profile.self, forKey: .profile)
        likes = try c.decode([Int: Int].self, forKey: .likes)
        follows = try c.decode([Int: Int].self, forKey: .follows)
        history = try c.decode([Int: PlayRecord].self, forKey: .history)
        comments = try c.decode([String: [Comment]].self, forKey: .comments)
        likedComments = try c.decode(Set<String>.self, forKey: .likedComments)
        messages = try c.decode([Int: [DirectMessage]].self, forKey: .messages)
        localNotices = try c.decode([Notice].self, forKey: .localNotices)
        readNotices = try c.decode(Set<String>.self, forKey: .readNotices)
        customTitles = try c.decode([String: String].self, forKey: .customTitles)
        let legacy = try decoder.container(keyedBy: LegacyKey.self)
        if let previous = try legacy.decodeIfPresent([Int: Int].self, forKey: .likes) {
            likes.merge(previous, uniquingKeysWith: max)
            migratedLegacyLikes = true
        }
    }

    init(seed: SocialSeed? = nil) {
        guard let seed else { return }
        profile = seed.profile ?? Profile()
        for entry in (seed.likes ?? []) + (seed.legacyLikes ?? []) {
            guard let id = entry.messageID else { continue }
            likes[id] = max(likes[id] ?? entry.created, entry.created)
        }
        for entry in seed.follows ?? [] {
            if let id = entry.topicID { follows[id] = entry.created }
        }
        for entry in seed.history ?? [] {
            if let id = entry.messageID {
                history[id] = PlayRecord(playedAt: entry.playedAt, count: entry.count)
            }
        }
        comments = Dictionary(grouping: seed.comments ?? [], by: \.groupKey)
        let chronological = (seed.messages ?? []).sorted { $0.created < $1.created }
        messages = Dictionary(grouping: chronological, by: \.topicID)
        for notice in seed.notifications ?? [] {
            if notice.kind == "post", let topic = notice.topicID, let key = notice.groupKey {
                if notice.read { readNotices.insert(Self.postNoticeID(topic, key)) }
            } else {
                localNotices.append(notice)
            }
        }
        customTitles = (seed.customTitles ?? [:]).compactMapValues { $0.nonEmpty }
    }

    static var now: Int { Int(Date().timeIntervalSince1970) }

    mutating func toggleLike(_ id: Int) { likes[id] = likes[id] == nil ? Self.now : nil }
    mutating func toggleFollow(_ id: Int) { follows[id] = follows[id] == nil ? Self.now : nil }

    mutating func recordPlay(_ id: Int) {
        history[id] = PlayRecord(playedAt: Self.now, count: (history[id]?.count ?? 0) + 1)
    }

    mutating func setTitle(_ title: String, for key: String) {
        customTitles[key] = title.nonEmpty
    }

    @discardableResult
    mutating func addComment(_ text: String, to key: String, replyingTo parent: Comment? = nil) -> String? {
        guard let body = text.nonEmpty else { return nil }
        let comment = Comment(id: UUID().uuidString, groupKey: key, text: body, created: Self.now,
                              replyToID: parent?.groupKey == key ? parent?.id : nil)
        comments[key, default: []].append(comment)
        return comment.id
    }

    mutating func deleteComment(_ comment: Comment) {
        comments[comment.groupKey]?.removeAll { $0.id == comment.id }
        likedComments.remove(comment.id)
    }

    mutating func toggleCommentLike(_ id: String) {
        if !likedComments.insert(id).inserted { likedComments.remove(id) }
    }

    func comments(for key: String, order: CommentOrder) -> [Comment] {
        let list = comments[key] ?? []
        if order == .oldest { return list.sorted { $0.created < $1.created } }
        return list.reversed().sorted {
            if order == .hottest, likedComments.contains($0.id) != likedComments.contains($1.id) {
                return likedComments.contains($0.id)
            }
            return $0.created > $1.created
        }
    }

    mutating func send(_ text: String, to topicID: Int) {
        guard let body = text.nonEmpty else { return }
        let message = DirectMessage(id: UUID().uuidString, topicID: topicID, text: body,
                                    mine: true, created: Self.now, read: true)
        messages[topicID, default: []].append(message)
    }

    mutating func markConversationRead(_ topicID: Int) {
        guard var list = messages[topicID] else { return }
        for index in list.indices { list[index].read = true }
        messages[topicID] = list
    }

    var conversations: [Conversation] {
        messages.compactMap { topicID, list -> Conversation? in
            guard let last = list.last else { return nil }
            return Conversation(id: topicID, last: last, unread: list.filter { !$0.mine && !$0.read }.count)
        }.sorted {
            if $0.last.created == $1.last.created { return $0.id > $1.id }
            return $0.last.created > $1.last.created
        }
    }

    private static func postNoticeID(_ topicID: Int, _ key: String) -> String {
        "post-\(topicID)-\(key)"
    }

    private func allNotices(in catalog: Catalog) -> [Notice] {
        var notices = localNotices
        for topicID in catalog.relations(for: Me.localID, social: self).outgoing {
            guard let post = catalog.latestByTopic[topicID] else { continue }
            let id = Self.postNoticeID(topicID, post.groupKey)
            notices.append(Notice(id: id, kind: "post", topicID: topicID, groupKey: post.groupKey,
                                  text: "发布了新作品", created: post.date, read: readNotices.contains(id)))
        }
        return notices
    }

    func notifications(in catalog: Catalog) -> [Notice] {
        Array(allNotices(in: catalog).sorted {
            $0.created == $1.created ? $0.id > $1.id : $0.created > $1.created
        }.prefix(40))
    }

    mutating func markAllRead(in catalog: Catalog) {
        let all = allNotices(in: catalog)
        markRead(all)
    }

    mutating func markRead(_ notices: [Notice]) {
        let ids = Set(notices.map(\.id))
        readNotices.formUnion(ids)
        for index in localNotices.indices where ids.contains(localNotices[index].id) {
            localNotices[index].read = true
        }
    }
}
