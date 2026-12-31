import SwiftUI

@MainActor
struct NotificationsView: View {
    @Environment(WorldStore.self) private var store
    @State private var filter = Filter.all
    @State private var destination: Route?

    private enum Filter: String, CaseIterable {
        case all = "全部", posts = "新作品", system = "系统"

        func matches(_ notice: Notice) -> Bool {
            switch self {
            case .all: return true
            case .posts: return notice.kind == "post"
            case .system: return notice.kind != "post"
            }
        }
    }

    var body: some View {
        let notices = store.notifications
        let filtered = notices.filter(filter.matches)
        ScrollView {
            LazyVStack(spacing: 18) {
                Picker("通知分类", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { option in
                        let number = notices.filter { option.matches($0) && !$0.read }.count
                        Text(number > 0 ? "\(option.rawValue) \(number)" : option.rawValue).tag(option)
                    }
                }.pickerStyle(.segmented)
                if filtered.isEmpty {
                    NoResults(title: "暂无通知", symbol: "bell", hint: "关注账号后可在这里查看最新作品。")
                }
                ForEach(filtered) { notice in
                    row(notice)
                    Divider()
                }
            }.padding()
        }
        .navigationTitle("通知")
        .navigationDestination(item: $destination) { route in Destination(route: route) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("全部已读") {
                    let catalog = store.catalog
                    store.change { $0.markAllRead(in: catalog) }
                }
                .disabled(store.notificationUnread == 0)
            }
        }
        .refreshable { await store.refresh() }
    }

    private func row(_ notice: Notice) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let id = notice.topicID, id != 0, store.user(id) != nil {
                AvatarLink(topicID: id)
            } else {
                Image(systemName: "bell.circle.fill").font(.largeTitle)
                    .foregroundStyle(.orange).frame(width: 44)
            }
            if let target = route(for: notice) {
                Button {
                    if !notice.read { store.change { $0.markRead([notice]) } }
                    destination = target
                } label: {
                    summary(notice)
                }.contentShape(Rectangle())
                .buttonStyle(.plain)
            } else {
                summary(notice)
                if !notice.read {
                    Button("标为已读") { store.change { $0.markRead([notice]) } }
                        .font(.caption)
                }
            }
        }
    }

    private func summary(_ notice: Notice) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(notice.topicID.flatMap { store.user($0)?.name } ?? "系统通知").font(.headline)
                Text(notice.text).font(.callout).multilineTextAlignment(.leading)
                Timestamp(seconds: notice.created)
            }
            Spacer()
            if !notice.read {
                Circle().fill(.red).frame(width: 9, height: 9).accessibilityLabel("未读")
            }
            if let key = notice.groupKey, let post = store.post(key) {
                CoverImage(media: post.cover, width: .small).frame(width: 48, height: 60)
            }
        }
    }

    private func route(for notice: Notice) -> Route? {
        if let key = notice.groupKey, store.post(key) != nil { return .post(key) }
        if let id = notice.topicID, store.user(id) != nil { return .account(id) }
        return nil
    }
}
