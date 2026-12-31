import SwiftUI

// Keep only the page keys. Social edits should update visible rows without
// changing the scroll position or invalidating the cursor.
@MainActor
struct PagedFeed<Content: View>: View {
    @Environment(WorldStore.self) private var store
    let query: FeedQuery
    @ViewBuilder var content: ([Post], PageTrigger) -> Content
    @State private var keys: [String] = []
    @State private var cursor: String?
    @State private var loaded: Filter?

    private struct Filter: Equatable {
        let query: FeedQuery
        let revision: Int
        let titles: [String: String]
    }

    var body: some View {
        let filter = Filter(query: query, revision: store.revision,
                            titles: query.q.trimmed.isEmpty ? [:] : store.social.customTitles)
        let current = cursor
        let trigger = PageTrigger(tail: Set(keys.suffix(6))) {
            guard loaded == filter, let current, current == cursor else { return }
            let page = store.catalog.feed(query, social: store.social, after: current)
            keys.append(contentsOf: page.posts.map(\.id))
            cursor = page.nextCursor
        }
        Group {
            // Query changes must never present the previous account's keys
            // while the onChange callback is preparing the new first page.
            if loaded?.query != query {
                ProgressView("正在整理作品")
            } else {
                content(keys.compactMap { store.post($0) }, trigger)
            }
        }
        .onChange(of: filter, initial: true) { _, value in
            guard loaded != value else { return }
            let previous = loaded?.query == value.query ? keys : []
            let page = store.catalog.refreshedFeed(query, social: store.social, previousKeys: previous)
            loaded = value
            keys = page.posts.map(\.id)
            cursor = page.nextCursor
        }
    }
}

struct PageTrigger {
    var tail: Set<String> = []
    var next: () -> Void = {}

    func appeared(_ key: String) {
        if tail.contains(key) { next() }
    }
}
