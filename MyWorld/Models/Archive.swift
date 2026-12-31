import Foundation

// IDs may be encoded as either numbers or decimal strings. Never pass an
// album identifier through a floating point representation.
extension KeyedDecodingContainer {
    func string(_ key: Key) -> String? {
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int64.self, forKey: key) { return String(value) }
        if let value = try? decode(UInt64.self, forKey: key) { return String(value) }
        return nil
    }

    func integer(_ key: Key) -> Int? {
        (try? decode(Int.self, forKey: key)) ?? string(key).flatMap(Int.init)
    }

    func flag(_ key: Key) -> Bool {
        if let value = try? decode(Bool.self, forKey: key) { return value }
        return integer(key) == 1 || string(key) == "true"
    }

    func requiredInt(_ key: Key) throws -> Int {
        guard let value = integer(key) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "缺少有效编号")
        }
        return value
    }
}

enum MediaKind: String, Codable, CaseIterable {
    case video, image, audio

    var label: String {
        switch self {
        case .video: return "视频"
        case .image: return "图片"
        case .audio: return "音频"
        }
    }
}

struct Media: Codable, Identifiable {
    let id: Int
    let topicID: Int
    let title: String
    let caption: String
    let size: Int
    let mime: String
    let duration: Double
    let date: Int
    let hasThumb: Bool
    let kind: MediaKind
    let width: Int
    let height: Int
    let groupedID: String?

    var groupKey: String { groupedID.map { "g" + $0 } ?? "m\(id)" }
    var ratio: CGFloat {
        width > 0 && height > 0 ? CGFloat(width) / CGFloat(height) : 1
    }

    enum CodingKeys: String, CodingKey {
        case id = "msg_id", topicID = "topic_id", hasThumb = "has_thumb", groupedID = "grouped_id"
        case title, caption, size, mime, duration, date, kind, width, height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.requiredInt(.id)
        topicID = try c.requiredInt(.topicID)
        title = c.string(.title) ?? ""
        caption = c.string(.caption) ?? ""
        size = c.integer(.size) ?? 0
        let contentType = c.string(.mime) ?? ""
        mime = contentType
        duration = (try? c.decode(Double.self, forKey: .duration)) ?? Double(c.string(.duration) ?? "") ?? 0
        date = c.integer(.date) ?? 0
        hasThumb = c.flag(.hasThumb)
        let type = c.string(.kind) ?? String(contentType.prefix { $0 != "/" })
        kind = MediaKind(rawValue: type) ?? .image
        width = c.integer(.width) ?? 0
        height = c.integer(.height) ?? 0
        groupedID = c.string(.groupedID).flatMap { $0.isEmpty ? nil : $0 }
    }
}

struct ArchivePacket: Decodable {
    let topics: [Int: String]
    let rows: [Media]
    let updated: [Media]
    let deleted: Set<Int>
    let lastMessageID: Int
    let lastScannedID: Int
    let social: SocialSeed?
    let containsMediaList: Bool
    let containsDelta: Bool

    private struct Topic: Decodable {
        let id: Int
        let title: String
        enum CodingKeys: String, CodingKey { case id, title }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.requiredInt(.id)
            title = c.string(.title) ?? ""
        }
    }

    enum CodingKeys: String, CodingKey {
        case topics, media, items, videos, rows, updated, deleted, social
        case lastMessageID = "last_msg_id", lastScannedID = "last_scanned_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var titles: [Int: String] = [:]
        if let dictionary = try? c.decode([String: String].self, forKey: .topics) {
            for (id, title) in dictionary {
                if let key = Int(id) { titles[key] = title }
            }
        } else {
            for topic in try c.decodeIfPresent([Topic].self, forKey: .topics) ?? [] {
                titles[topic.id] = topic.title
            }
        }
        topics = titles
        var media: [Media]?
        for key in [CodingKeys.media, .items, .videos, .rows] {
            if let list = try c.decodeIfPresent([Media].self, forKey: key) {
                media = list
                break
            }
        }
        containsMediaList = media != nil
        containsDelta = media != nil || c.contains(.deleted) || c.contains(.updated)
            || c.contains(.lastMessageID) || c.contains(.lastScannedID) || c.contains(.topics)
        rows = media ?? []
        updated = try c.decodeIfPresent([Media].self, forKey: .updated) ?? []
        if let ids = try? c.decode([String].self, forKey: .deleted) {
            deleted = Set(ids.compactMap(Int.init))
        } else {
            deleted = try c.decodeIfPresent(Set<Int>.self, forKey: .deleted) ?? []
        }
        lastMessageID = c.integer(.lastMessageID) ?? 0
        lastScannedID = c.integer(.lastScannedID) ?? 0
        social = try c.decodeIfPresent(SocialSeed.self, forKey: .social)
    }
}

struct Archive: Codable {
    private(set) var topics: [Int: String] = [:]
    private(set) var media: [Int: Media] = [:]
    private(set) var rowOrder: [Int] = []
    private(set) var deleted: Set<Int> = []
    private(set) var since = 0

    mutating func merge(_ packet: ArchivePacket) {
        topics.merge(packet.topics) { _, new in new }
        deleted.formUnion(packet.deleted)
        for id in packet.deleted { media[id] = nil }
        if !packet.deleted.isEmpty { rowOrder.removeAll(where: packet.deleted.contains) }
        for row in packet.rows + packet.updated where !deleted.contains(row.id) {
            if media[row.id] == nil { rowOrder.append(row.id) }
            media[row.id] = row
        }
        let watermark = max(packet.lastMessageID, packet.lastScannedID)
        since = max(since, watermark > 0 ? watermark : (packet.rows.map(\.id).max() ?? 0))
    }
}
