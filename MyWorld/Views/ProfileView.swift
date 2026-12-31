import SwiftUI

@MainActor
struct ProfileView: View {
    @Environment(WorldStore.self) private var store
    @Environment(SessionController.self) private var session
    let topicID: Int
    @State private var activity = false
    @State private var editing = false
    @State private var signingOut = false

    private var isMe: Bool { topicID == 0 }

    var body: some View {
        let account = store.user(topicID)
        PagedFeed(query: FeedQuery(topic: isMe ? nil : topicID)) { posts, trigger in
            ScrollView {
                LazyVStack(spacing: 14, pinnedViews: [.sectionHeaders]) {
                    header(account).padding(.horizontal, 16)
                    if isMe { shortcuts }
                    Section {
                        if posts.isEmpty {
                            NoResults()
                        } else {
                            PostGrid(posts: posts, style: activity ? .activity : .works, trigger: trigger)
                                .padding(.horizontal, 10)
                        }
                    } header: {
                        Picker("作品展示", selection: $activity) {
                            Text("作品 \(isMe ? store.me.posts : account?.posts ?? 0)").tag(false)
                            Text("动态").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(.background)
                    }
                }
                .padding(.bottom)
            }
            .refreshable { await store.refresh() }
        }
        .navigationTitle(isMe ? "我的" : store.name(topicID))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("编辑资料", systemImage: "pencil") { editing = true }
                        Button(role: .destructive) { signingOut = true } label: {
                            Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }.accessibilityLabel("账号设置")
                }
            }
        }
        .sheet(isPresented: $editing) { EditProfileView(profile: store.social.profile) }
        .confirmationDialog("退出后需要重新输入令牌，本机资料和记录会保留。",
                            isPresented: $signingOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { session.disconnect() }
        }
    }

    private func header(_ user: User?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Avatar(topicID: topicID, size: 84)
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.name(topicID)).font(.title2.bold())
                    Text("@" + (isMe ? store.me.handle : user?.handle ?? "topic\(topicID)"))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.top, 16)
            Text(isMe ? store.me.bio.nonEmpty ?? "还没有填写简介" : user?.bio ?? "暂无账号资料")
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            if isMe {
                myStats
                Button("编辑资料") { editing = true }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.primary)
            } else if let user {
                HStack {
                    stat("关注", user.followingCount)
                    stat("粉丝", user.followers)
                    stat("获赞", likesReceived)
                }
                HStack(spacing: 12) {
                    FollowButton(topicID: topicID, expanded: true)
                    NavigationLink(value: Route.chat(topicID)) {
                        Label("私信", systemImage: "paperplane")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var likesReceived: Int {
        store.catalog.posts.filter { $0.topicID == topicID && store.social.likes[$0.messageID] != nil }.count
    }

    private var myStats: some View {
        HStack {
            NavigationLink(value: Route.contacts(.following)) { stat("关注", store.me.followingCount) }
            NavigationLink(value: Route.contacts(.followers)) { stat("粉丝", store.me.followers) }
            NavigationLink(value: Route.collection(.likes)) { stat("获赞", store.me.likes) }
        }.buttonStyle(.plain)
    }

    private func stat(_ label: String, _ number: Int) -> some View {
        VStack(spacing: 3) {
            Text(String(number)).font(.title3.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    private var shortcuts: some View {
        HStack(spacing: 0) {
            shortcut(.likes, "heart")
            shortcut(.favorites, "bookmark")
            shortcut(.history, "clock")
            shortcut(.comments, "bubble.left")
        }
        .padding(.vertical, 14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }

    private func shortcut(_ filter: CollectionFilter, _ icon: String) -> some View {
        NavigationLink(value: Route.collection(filter)) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(filter.rawValue).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

@MainActor
private struct EditProfileView: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile

    var body: some View {
        NavigationStack {
            Form {
                Section("名字") { TextField("名字", text: $profile.name) }
                Section("简介") {
                    TextField("介绍一下自己", text: $profile.bio, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle("编辑资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        profile.name = profile.name.trimmed
                        profile.bio = profile.bio.trimmed
                        store.change { $0.profile = profile }
                        dismiss()
                    }.disabled(profile.name.trimmed.isEmpty)
                }
            }
        }
    }
}
