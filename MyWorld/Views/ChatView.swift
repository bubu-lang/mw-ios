import SwiftUI

@MainActor
struct ChatView: View {
    @Environment(WorldStore.self) private var store
    let topicID: Int
    @FocusState private var focused: Bool
    @State private var draft = ""

    var body: some View {
        let messages = store.social.messages[topicID] ?? []
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 16) {
                    Label("私信只保存在本机，对方不会收到或回复。", systemImage: "lock")
                        .font(.caption).foregroundStyle(.secondary)
                    if messages.isEmpty {
                        NoResults(title: "开始记录", symbol: "paperplane", hint: "在下方输入第一条私信。")
                    }
                    ForEach(messages) { message in
                        bubble(message).id(message.id)
                    }
                }.padding()
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.id) { _, id in
                if let id { withAnimation { reader.scrollTo(id, anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(placeholder: "发送私信…", text: $draft, focus: $focused) { text in
                    store.change { $0.send(text, to: topicID) }
                }
            }
        }
        .navigationTitle(store.name(topicID))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AvatarLink(topicID: topicID, size: 32) }
        }
        .onChange(of: messages.contains { !$0.mine && !$0.read }, initial: true) { _, hasUnread in
            if hasUnread {
                store.change { $0.markConversationRead(topicID) }
            }
        }
    }

    private func bubble(_ message: DirectMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if message.mine { Spacer(minLength: 40) } else { AvatarLink(topicID: topicID, size: 36) }
            VStack(alignment: message.mine ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .foregroundStyle(message.mine ? Color.onOcean : Color.primary)
                    .padding(.vertical, 10).padding(.horizontal, 14)
                    .background(message.mine ? Color.ocean : Color.surface,
                                in: RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
                Timestamp(seconds: message.created)
            }
            if message.mine { AvatarLink(topicID: 0, size: 36) } else { Spacer(minLength: 40) }
        }
    }
}
