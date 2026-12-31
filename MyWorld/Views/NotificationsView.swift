import SwiftUI

@MainActor
struct NotificationsView: View {
    @Environment(WorldStore.self) private var store
    @State private var destination: Route?

    var body: some View {
        let notices = store.notifications
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                if notices.isEmpty {
                    NoResults(title: "暂无通知", symbol: "bell", hint: "关注账号后可在这里查看最新作品。")
                }
                ForEach(Notice.Category.allCases, id: \.self) { category in
                    let group = notices.filter { $0.category == category }
                    if !group.isEmpty {
                        Section {
                            ForEach(group) { notice in
                                row(notice)
                            }
                        } header: {
                            header(category, notices: group)
                        }
                    }
                }
            }
        }
        .navigationTitle("通知")
        .navigationDestination(item: $destination) { route in Destination(route: route) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("全部已读") {
                    let catalog = store.catalog
                    store.change { $0.markAllRead(in: catalog) }
                }
                .disabled(!notices.contains { !$0.read })
            }
        }
        .refreshable { await store.refresh() }
    }

    private func header(_ category: Notice.Category, notices: [Notice]) -> some View {
        let unread = notices.filter { !$0.read }
        return HStack(spacing: 8) {
            Text(category.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
            UnreadBadge(count: unread.count)
            Spacer()
            if !unread.isEmpty {
                Button("标为已读") { store.change { $0.markRead(unread) } }
                    .font(.subheadline).frame(minHeight: 44)
                    .accessibilityLabel("将\(category.rawValue)标为已读")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(.background)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func row(_ notice: Notice) -> some View {
        let target = route(for: notice)
        return Button {
            if !notice.read { store.change { $0.markRead([notice]) } }
            if let target { destination = target }
        } label: {
            HStack(spacing: 12) {
                if let id = notice.topicID, id != 0, store.user(id) != nil {
                    Avatar(topicID: id, size: 48)
                } else {
                    Image(systemName: notice.category == .interactions ? "heart.fill" : "bell.fill")
                        .font(.title3).foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.orange.gradient, in: Circle())
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(notice.topicID.flatMap { store.user($0)?.name } ?? notice.category.rawValue)
                        .font(.subheadline.weight(.semibold))
                    if !notice.text.isEmpty {
                        Text(notice.text).font(.subheadline).multilineTextAlignment(.leading)
                            .foregroundStyle(notice.read ? Color.secondary : Color.primary)
                    }
                    Timestamp(seconds: notice.created)
                }
                Spacer(minLength: 0)
                if !notice.read {
                    Circle().fill(.red).frame(width: 9, height: 9).accessibilityLabel("未读")
                }
                if let key = notice.groupKey, let post = store.post(key) {
                    CoverImage(media: post.cover, width: .small, mode: .fill)
                        .frame(width: 48, height: 60).clipShape(RoundedRectangle(cornerRadius: 6))
                } else if target != nil {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(notice.read && target == nil)
        .accessibilityHint(target == nil ? "标为已读" : "查看详情")
    }

    private func route(for notice: Notice) -> Route? {
        if let key = notice.groupKey, store.post(key) != nil { return .post(key) }
        if let id = notice.topicID, store.user(id) != nil { return .account(id) }
        return nil
    }
}
