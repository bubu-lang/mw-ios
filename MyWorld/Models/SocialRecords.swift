import Foundation

struct Profile: Codable, Equatable {
    var name = "Lang"
    var bio = ""

    enum CodingKeys: String, CodingKey { case name, bio }
}

extension Profile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.string(.name)?.nonEmpty ?? "Lang"
        bio = c.string(.bio) ?? ""
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonEmpty: String? { trimmed.isEmpty ? nil : trimmed }
}

struct PlayRecord: Codable {
    let playedAt: Int
    let count: Int

    enum CodingKeys: String, CodingKey { case playedAt = "played_at", count = "cnt" }
}

struct Comment: Identifiable, Codable {
    let id: String
    let groupKey: String
    let text: String
    let created: Int

    enum CodingKeys: String, CodingKey { case id, groupKey = "group_key", text, created }
}

extension Comment {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? UUID().uuidString
        groupKey = try c.decode(String.self, forKey: .groupKey)
        text = c.string(.text) ?? ""
        created = c.integer(.created) ?? 0
    }
}

struct DirectMessage: Identifiable, Codable {
    let id: String
    let topicID: Int
    let text: String
    let mine: Bool
    let created: Int
    var read: Bool

    enum CodingKeys: String, CodingKey { case id, topicID = "topic_id", text, mine, created, read }
}

extension DirectMessage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? UUID().uuidString
        topicID = try c.requiredInt(.topicID)
        text = c.string(.text) ?? ""
        mine = c.flag(.mine)
        created = c.integer(.created) ?? 0
        read = c.flag(.read)
    }
}

struct Conversation: Identifiable {
    let id: Int
    let last: DirectMessage
    let unread: Int
}

struct Notice: Identifiable, Codable {
    let id: String
    let kind: String
    let topicID: Int?
    let groupKey: String?
    let text: String
    let created: Int
    var read: Bool

    enum CodingKeys: String, CodingKey {
        case id, kind, topicID = "topic_id", groupKey = "group_key", text, created, read
    }
}

extension Notice {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? UUID().uuidString
        kind = c.string(.kind) ?? "system"
        topicID = c.integer(.topicID)
        groupKey = c.string(.groupKey)?.nonEmpty
        text = c.string(.text) ?? ""
        created = c.integer(.created) ?? 0
        read = c.flag(.read)
    }
}

struct SocialSeed: Decodable {
    struct Entry: Decodable {
        let messageID: Int?
        let topicID: Int?
        let created: Int
        let playedAt: Int
        let count: Int

        enum CodingKeys: String, CodingKey {
            case messageID = "msg_id", topicID = "topic_id", created, playedAt = "played_at", count = "cnt"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            messageID = c.integer(.messageID)
            topicID = c.integer(.topicID)
            created = c.integer(.created) ?? 0
            playedAt = c.integer(.playedAt) ?? 0
            count = c.integer(.count) ?? 1
        }
    }

    let likes: [Entry]?
    let favorites: [Entry]?
    let follows: [Entry]?
    let history: [Entry]?
    let comments: [Comment]?
    let messages: [DirectMessage]?
    let notifications: [Notice]?
    let customTitles: [String: String]?
    let profile: Profile?

    enum CodingKeys: String, CodingKey {
        case likes, favorites, follows, history, comments, messages, notifications, profile
        case customTitles = "custom_titles"
    }
}
