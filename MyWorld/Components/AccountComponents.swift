import SwiftUI

@MainActor
struct Avatar: View {
    @Environment(WorldStore.self) private var store
    let topicID: Int
    var size: CGFloat = 44

    var body: some View {
        let hue = Double(topicID.magnitude % 31) / 31
        let color = topicID == 0 ? Color.ocean : Color(hue: hue, saturation: 0.58, brightness: 0.72)
        Circle().fill(color.gradient)
            .overlay {
                Text(String(store.name(topicID).prefix(1)))
                    .foregroundStyle(topicID == 0 ? Color.onOcean : Color.white)
                    .font(.system(size: size * 0.42, weight: .semibold))
                if let cover = store.user(topicID)?.coverMessageID {
                    RemoteImage(source: .thumbnail(cover, .small), mode: .fill, decorative: true)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

@MainActor
struct AvatarLink: View {
    @Environment(WorldStore.self) private var store
    let topicID: Int
    var size: CGFloat = 44

    var body: some View {
        NavigationLink(value: Route.account(topicID)) {
            Avatar(topicID: topicID, size: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看\(store.name(topicID))的主页")
    }
}

@MainActor
struct FollowButton: View {
    @Environment(WorldStore.self) private var store
    let topicID: Int
    var expanded = false

    var body: some View {
        let following = store.social.follows[topicID] != nil
        Button {
            store.change { $0.toggleFollow(topicID) }
        } label: {
            Text(following ? "已关注" : "关注")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(following ? Color.primary : Color.onOcean)
                .padding(.horizontal, 14)
                .frame(maxWidth: expanded ? .infinity : nil, minHeight: expanded ? 42 : 34)
                .background(following ? Color.surface : Color.ocean,
                            in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: following)
    }
}

@MainActor
struct AccountRow: View {
    let user: User
    var chat = false

    var body: some View {
        HStack(spacing: 12) {
            AvatarLink(topicID: user.id, size: 50)
            NavigationLink(value: chat ? Route.chat(user.id) : Route.account(user.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(user.name).font(.headline).lineLimit(1)
                    Text(user.bio).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if chat {
                NavigationLink(value: Route.chat(user.id)) {
                    Image(systemName: "paperplane").frame(width: 40, height: 40)
                }.accessibilityLabel("发私信")
            } else {
                FollowButton(topicID: user.id)
            }
        }
        .padding(.vertical, 6)
    }
}
