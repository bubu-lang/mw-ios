import SwiftUI

@MainActor
struct ProfileView: View {
    @Environment(WorldStore.self) private var store
    @Environment(SessionController.self) private var session
    let topicID: Int
    @State private var activity = false
    @State private var playback = InlinePlayback()
    @State private var comments: Post?
    @State private var editing = false
    @State private var signingOut = false

    private var isMe: Bool { topicID == 0 }

    var body: some View {
        Group {
            if isMe {
                myProfile(store.me)
            } else if let user = store.user(topicID) {
                accountProfile(user)
            } else {
                NoResults(title: "找不到这个账号", symbol: "person.crop.circle.badge.questionmark",
                          hint: "该账号可能已经从索引中移除。")
            }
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
        .commentsSheet($comments)
        .confirmationDialog("退出后需要重新输入令牌，本机资料和记录会保留。",
                            isPresented: $signingOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { session.disconnect() }
        }
    }

    private func myProfile(_ me: Me) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                identity(handle: me.handle, bio: me.bio.nonEmpty ?? "还没有填写简介")
                HStack(spacing: 0) {
                    NavigationLink(value: Route.contacts(.following)) {
                        stat("关注", me.followingCount)
                    }.buttonStyle(.plain)
                    stat("粉丝", me.followers)
                    stat("获赞", me.likesReceived)
                }
                Button("编辑资料") { editing = true }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.primary)
                Text("我的记录").font(.headline).padding(.top, 6)
                VStack(spacing: 0) {
                    record(.likes, icon: "heart", count: me.likes)
                    Divider().padding(.leading, 56)
                    record(.history, icon: "clock", count: me.history)
                    Divider().padding(.leading, 56)
                    record(.comments, icon: "bubble.left", count: me.comments)
                }
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(18)
        }
        .refreshable { await store.refresh() }
    }

    private func record(_ filter: CollectionFilter, icon: String, count: Int) -> some View {
        NavigationLink(value: Route.collection(filter)) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3).frame(width: 28)
                Text(filter.rawValue).font(.body.weight(.medium))
                Spacer()
                Text(String(count)).monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func accountProfile(_ user: User) -> some View {
        PagedFeed(query: FeedQuery(topic: user.id)) { posts, trigger in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    VStack(alignment: .leading, spacing: 16) {
                        identity(handle: user.handle, bio: user.bio)
                        HStack(spacing: 0) {
                            stat("关注", user.followingCount)
                            stat("粉丝", user.followers)
                            stat("获赞", store.catalog.likesReceived(by: user.id, social: store.social))
                        }
                        HStack(spacing: 12) {
                            FollowButton(topicID: user.id, expanded: true)
                            NavigationLink(value: Route.chat(user.id)) {
                                Label("私信", systemImage: "paperplane")
                                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
                                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    Section {
                        if posts.isEmpty {
                            NoResults()
                        } else if activity {
                            ForEach(posts) { post in
                                TimelineRow(post: post, linksToAccount: false, playback: $playback,
                                            playbackAllowed: activity && comments == nil) { comments = post }
                                    .onAppear { trigger.appeared(post.id) }
                            }
                        } else {
                            WorksGrid(posts: posts, trigger: trigger)
                        }
                    } header: {
                        HStack(spacing: 0) {
                            tab("作品 \(user.posts)", icon: "square.grid.3x3", showsActivity: false)
                            tab("动态", icon: "rectangle.grid.1x2", showsActivity: true)
                        }
                        .background(.background)
                        .overlay(alignment: .bottom) { Divider() }
                    }
                }
            }
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .refreshable { await store.refresh() }
        }
        .id(user.id)
        .onDisappear { playback.stop() }
    }

    private func tab(_ title: String, icon: String, showsActivity: Bool) -> some View {
        let selected = activity == showsActivity
        return Button {
            guard !selected else { return }
            playback.stop()
            activity = showsActivity
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) {
                    if selected { Rectangle().fill(.primary).frame(height: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func identity(handle: String, bio: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Avatar(topicID: topicID, size: 84)
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.name(topicID)).font(.title2.bold())
                    Text("@" + handle).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(bio).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    private func stat(_ label: String, _ number: Int) -> some View {
        VStack(spacing: 3) {
            Text(String(number)).font(.title3.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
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
