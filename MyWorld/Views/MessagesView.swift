import SwiftUI

@MainActor
struct MessagesView: View {
    @Environment(WorldStore.self) private var store

    var body: some View {
        let inbox = store.inbox
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                notificationLink(inbox)
                Divider().padding(.vertical, 6)
                Text("私信")
                    .font(.headline).padding(.vertical, 10)
                    .accessibilityAddTraits(.isHeader)
                if inbox.conversations.isEmpty {
                    VStack(spacing: 0) {
                        NoResults(title: "还没有私信", symbol: "bubble.left.and.bubble.right",
                                  hint: "选择一个账号，开始记录。")
                        NavigationLink("选择账号", value: Route.contacts(.compose))
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ForEach(inbox.conversations) { conversation in
                        conversationRow(conversation)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .navigationTitle("收件箱")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text("收件箱").font(.headline)
                    UnreadBadge(count: inbox.unread)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.contacts(.compose)) {
                    Image(systemName: "square.and.pencil")
                        .font(.title3.weight(.medium)).foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("发起私信")
            }
        }
        .refreshable { await store.refresh() }
    }

    private func notificationLink(_ inbox: Inbox) -> some View {
        let unread = inbox.notificationUnread
        let latest = inbox.notifications.first
        return NavigationLink(value: Route.notices) {
            HStack(spacing: 16) {
                Image(systemName: "bell.fill")
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.orange.gradient, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        UnreadBadge(count: unread)
                            .offset(x: 6, y: -3)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("通知").font(.headline)
                        Spacer(minLength: 4)
                        if let latest { Timestamp(seconds: latest.created) }
                    }
                    Text(notificationPreview(latest))
                        .font(.subheadline).lineLimit(1)
                        .foregroundStyle(unread > 0 ? Color.primary : Color.secondary)
                }
                Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption.bold())
            }
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func notificationPreview(_ notice: Notice?) -> String {
        guard let notice else { return "关注动态和系统通知" }
        if let id = notice.topicID, let user = store.user(id) {
            return user.name + " " + notice.text
        }
        return notice.text.nonEmpty ?? notice.category.rawValue
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        let unread = conversation.unread > 0
        return NavigationLink(value: Route.chat(conversation.id)) {
            HStack(spacing: 14) {
                Avatar(topicID: conversation.id, size: 58)
                VStack(spacing: 6) {
                    HStack {
                        Text(store.name(conversation.id))
                            .font(.body.weight(unread ? .bold : .semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        Timestamp(seconds: conversation.last.created)
                            .lineLimit(1).layoutPriority(1)
                    }
                    HStack(spacing: 8) {
                        Text((conversation.last.mine ? "我：" : "") + conversation.last.text)
                            .font(.subheadline.weight(unread ? .medium : .regular))
                            .foregroundStyle(unread ? Color.primary : Color.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        UnreadBadge(count: conversation.unread).layoutPriority(1)
                    }
                }
                .frame(minHeight: 58)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
