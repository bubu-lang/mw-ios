import Foundation

struct Author: Identifiable {
    let id: Int
    let name: String
}

struct Post: Identifiable {
    let groupKey: String
    let author: Author
    let items: [Media]
    let date: Int
    let maxMessageID: Int
    let size: Int
    let caption: String
    let kinds: [MediaKind]
    var customTitle: String?
    var fav = false
    var liked = false
    var commentCount = 0
    var following = false

    // Only nonempty groups from the archive can construct a post.
    fileprivate init?(groupKey: String, rows: [Media], names: [Int: String]) {
        guard let first = rows.first else { return nil }
        self.groupKey = groupKey
        items = rows
        author = Author(id: first.topicID, name: names[first.topicID] ?? "账号 \(first.topicID)")
        date = rows.map(\.date).max() ?? first.date
        maxMessageID = rows.map(\.id).max() ?? first.id
        size = rows.reduce(0) { $0 + $1.size }
        caption = rows.lazy.compactMap { $0.caption.nonEmpty }.first ?? ""
        kinds = Set(rows.map(\.kind)).sorted { $0.rawValue < $1.rawValue }
    }

    var id: String { groupKey }
    var cover: Media { items[0] }
    var messageID: Int { cover.id }
    var topicID: Int { author.id }
    var topicTitle: String { author.name }
    var kind: MediaKind { cover.kind }
    var width: Int { cover.width }
    var height: Int { cover.height }
    var duration: Double { cover.duration }
    var hasThumb: Bool { cover.hasThumb }
    var count: Int { items.count }
    var title: String { customTitle ?? caption }
    var likeCount: Int { liked ? 1 : 0 }
    var cursor: String { "\(date)_\(maxMessageID)" }

    func applying(_ social: SocialState) -> Self {
        var post = self
        post.customTitle = social.customTitles[id]
        post.fav = social.favorites[messageID] != nil
        post.liked = social.likes[messageID] != nil
        post.commentCount = social.comments[id]?.count ?? 0
        post.following = social.follows[topicID] != nil
        return post
    }
}

struct User: Identifiable {
    let id: Int
    let name: String
    let count: Int
    let posts: Int
    let videos: Int
    let images: Int
    let audios: Int
    let latest: Int
    let coverMessageID: Int?
    var following = false

    var followers: Int { following ? 1 : 0 }
    var followingCount: Int { 0 }
    var handle: String { "topic\(id)" }
    var bio: String { "\(posts) 条作品 · \(videos) 视频 · \(images) 图片" }

    init(id: Int, name: String, posts: [Post]) {
        self.id = id
        self.name = name
        self.posts = posts.count
        let items = posts.flatMap(\.items)
        count = items.count
        videos = items.filter { $0.kind == .video }.count
        images = items.filter { $0.kind == .image }.count
        audios = items.filter { $0.kind == .audio }.count
        latest = posts.first?.date ?? 0
        coverMessageID = items.max {
            $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date
        }?.id
    }
}

struct Me: Identifiable {
    let id = 0
    let handle = "lang"
    let name: String
    let bio: String
    let followingCount: Int
    let likes: Int
    let favorites: Int
    let comments: Int
    let history: Int
    let posts: Int
    let accounts: Int
    var followers: Int { accounts }

    init(catalog: Catalog, social: SocialState) {
        name = social.profile.name
        bio = social.profile.bio
        followingCount = social.follows.count
        likes = social.likes.count
        favorites = social.favorites.count
        comments = social.comments.values.reduce(0) { $0 + $1.count }
        history = social.history.count
        posts = catalog.posts.count
        accounts = catalog.users.count
    }
}

struct Catalog {
    let posts: [Post]
    let postsByKey: [String: Post]
    let keysByMessage: [Int: String]
    let latestByTopic: [Int: Post]
    let users: [Int: User]

    init(_ archive: Archive = Archive()) {
        var names = archive.topics
        for media in archive.media.values where names[media.topicID]?.nonEmpty == nil {
            names[media.topicID] = "账号 \(media.topicID)"
        }
        let rows = archive.rowOrder.compactMap { archive.media[$0] }
        let groups = Dictionary(grouping: rows, by: \.groupKey)
        let sorted = groups.compactMap { Post(groupKey: $0.key, rows: $0.value, names: names) }
            .sorted {
                if $0.date == $1.date { return $0.maxMessageID > $1.maxMessageID }
                return $0.date > $1.date
            }
        posts = sorted
        postsByKey = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0) })
        keysByMessage = archive.media.mapValues(\.groupKey)
        let grouped = Dictionary(grouping: sorted, by: \.topicID)
        latestByTopic = grouped.compactMapValues { $0.first }
        var accounts: [Int: User] = [:]
        for (id, title) in names {
            accounts[id] = User(id: id, name: title, posts: grouped[id] ?? [])
        }
        users = accounts
    }

    func user(_ id: Int, social: SocialState) -> User? {
        guard var user = users[id] else { return nil }
        user.following = social.follows[id] != nil
        return user
    }

    func accounts(matching query: String = "", social: SocialState) -> [User] {
        let q = query.trimmed
        return users.values.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
            .compactMap { user($0.id, social: social) }
            .sorted { $0.posts == $1.posts ? $0.id < $1.id : $0.posts > $1.posts }
    }

    func searchUsers(_ query: String, social: SocialState) -> [User] {
        Array(accounts(matching: query, social: social).prefix(20))
    }
}
