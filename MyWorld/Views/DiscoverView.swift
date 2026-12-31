import SwiftUI

struct DiscoverHeader {
    let placeholder = "搜索账号、作品"
    let searchRoute = Route.search
    let notificationRoute = Route.notices
    let unread: Int

    init(inbox: Inbox) {
        unread = inbox.unread
    }
}

@MainActor
struct DiscoverView: View {
    @Environment(WorldStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            header(DiscoverHeader(inbox: store.inbox))
            PagedFeed(query: FeedQuery()) { posts, trigger in
                ScrollView {
                    if posts.isEmpty {
                        NoResults()
                    } else {
                        PostGrid(posts: posts, trigger: trigger)
                    }
                }
                .refreshable { await store.refresh() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(_ header: DiscoverHeader) -> some View {
        HStack(spacing: 8) {
            NavigationLink(value: header.searchRoute) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.body.weight(.medium))
                    Text(header.placeholder).font(.body).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white.opacity(0.76))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(header.placeholder)
            NavigationLink(value: header.notificationRoute) {
                Image(systemName: "bell")
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 46, height: 46)
                    .overlay(alignment: .topTrailing) {
                        UnreadBadge(count: header.unread).allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("通知")
            .accessibilityValue("\(header.unread) 条未读")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
    }
}
