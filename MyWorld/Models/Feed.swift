import Foundation

extension Post {
    func matchingMedia(_ query: String) -> Media? {
        guard let term = query.nonEmpty else { return nil }
        return items.first {
            $0.title.localizedCaseInsensitiveContains(term) || $0.caption.localizedCaseInsensitiveContains(term)
        }
    }
}

struct FeedQuery: Hashable {
    var topic: Int?
    var topics: Set<Int>?
    var type: MediaKind?
    var q = ""

    func matches(_ post: Post) -> Bool {
        if let topic, post.topicID != topic { return false }
        if let topics, !topics.contains(post.topicID) { return false }
        if let type, !post.kinds.contains(type) { return false }
        guard let term = q.nonEmpty else { return true }
        return post.topicTitle.localizedCaseInsensitiveContains(term)
            || post.title.localizedCaseInsensitiveContains(term)
            || post.matchingMedia(term) != nil
    }
}

struct FeedPage {
    let posts: [Post]
    let nextCursor: String?
}

extension Catalog {
    // Keep the previous depth on refresh, including when new posts push the
    // current page farther down. Deleted or filtered posts cannot be anchors.
    func refreshedFeed(_ query: FeedQuery, social: SocialState, previousKeys: [String]) -> FeedPage {
        let tail = previousKeys.last { key in
            guard let post = postsByKey[key] else { return false }
            return query.matches(post.applying(social))
        }
        var page = feed(query, social: social)
        var results = page.posts
        while let cursor = page.nextCursor {
            let reachedTail = tail.map { key in results.contains { $0.id == key } } ?? true
            if results.count >= previousKeys.count && reachedTail { break }
            page = feed(query, social: social, after: cursor)
            results.append(contentsOf: page.posts)
        }
        return FeedPage(posts: results, nextCursor: page.nextCursor)
    }

    func feed(_ query: FeedQuery = FeedQuery(), social: SocialState,
              after cursor: String? = nil, limit: Int = 30) -> FeedPage {
        let limit = min(100, max(1, limit))
        var boundary: (date: Int, id: Int)?
        if let parts = cursor?.split(separator: "_"), parts.count == 2,
           let date = Int(parts[0]), let id = Int(parts[1]) {
            boundary = (date, id)
        }
        var results: [Post] = []
        for post in posts {
            if let boundary, post.date > boundary.date ||
                (post.date == boundary.date && post.maxMessageID >= boundary.id) { continue }
            let decorated = post.applying(social)
            guard query.matches(decorated) else { continue }
            if results.count == limit {
                return FeedPage(posts: results, nextCursor: results.last?.cursor)
            }
            results.append(decorated)
        }
        return FeedPage(posts: results, nextCursor: nil)
    }
}
