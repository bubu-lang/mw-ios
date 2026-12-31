import SwiftUI

@MainActor
struct MessagesView: View {
    @Environment(WorldStore.self) private var store

    var body: some View {
        let conversations = store.social.conversations
        ScrollView {
            LazyVStack(spacing: 0) {
                NavigationLink(value: Route.notices) {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.fill")
                            .font(.title3).foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(.orange.gradient, in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text("通知").font(.headline)
                            Text("关注动态和系统消息").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        UnreadBadge(count: store.notificationUnread)
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
                    }
                    .padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain).padding(.vertical, 12)
                if conversations.isEmpty {
                    NoResults(title: "还没有私信", symbol: "bubble.left.and.bubble.right",
                              hint: "选择一个账号，开始记录。")
                    NavigationLink("选择账号", value: Route.contacts(.compose)).buttonStyle(.bordered)
                } else {
                    ForEach(conversations) { conversation in
                        conversationRow(conversation)
                        Divider().padding(.leading, 66)
                    }
                }
            }.padding(.horizontal)
        }
        .navigationTitle("消息")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.contacts(.compose)) {
                    Image(systemName: "square.and.pencil")
                }.accessibilityLabel("发起私信")
            }
        }
        .refreshable { await store.refresh() }
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            AvatarLink(topicID: conversation.id, size: 54)
            NavigationLink(value: Route.chat(conversation.id)) {
                VStack(spacing: 6) {
                    HStack {
                        Text(store.name(conversation.id)).font(.headline).lineLimit(1)
                        Spacer()
                        Timestamp(seconds: conversation.last.created)
                    }
                    HStack {
                        Text((conversation.last.mine ? "我： " : "") + conversation.last.text)
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        UnreadBadge(count: conversation.unread)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.vertical, 13)
    }
}
