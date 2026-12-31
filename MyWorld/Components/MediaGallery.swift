import SwiftUI

struct HomeInsets {
    let top: CGFloat
    let bottom: CGFloat
    let leading: CGFloat
    let trailing: CGFloat

    // Render below playback controls so the progress line stays bright.
    var shade: some View {
        LinearGradient(colors: [.clear, .black.opacity(0.74)], startPoint: .top, endPoint: .bottom)
            .frame(height: 260 + bottom)
            .allowsHitTesting(false)
    }
}

@MainActor
struct MediaGallery: View {
    @Environment(\.scenePhase) private var scenePhase
    let post: Post
    let active: Bool
    let allowPlayback: Bool
    let zoomable: Bool
    let homeInsets: HomeInsets?
    let selectionChanged: ((Int) -> Void)?
    let doubleTap: () -> Void
    @State private var selectedID: Int

    init(post: Post, active: Bool, allowPlayback: Bool = true, zoomable: Bool = false,
         initialMessageID: Int? = nil, homeInsets: HomeInsets? = nil, selectionChanged: ((Int) -> Void)? = nil,
         doubleTap: @escaping () -> Void = {}) {
        self.post = post
        self.active = active
        self.allowPlayback = allowPlayback
        self.zoomable = zoomable
        self.homeInsets = homeInsets
        self.selectionChanged = selectionChanged
        self.doubleTap = doubleTap
        let start = post.items.first { $0.id == initialMessageID } ?? post.cover
        _selectedID = State(initialValue: start.id)
    }

    var body: some View {
        Group {
            if post.count == 1 {
                slide(post.cover, current: true)
            } else {
                let page = post.items.firstIndex { $0.id == selectedID } ?? 0
                TabView(selection: $selectedID) {
                    ForEach(post.items) { item in
                        slide(item, current: item.id == selectedID).tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .overlay(alignment: .topTrailing) {
                    Text("\(page + 1) / \(post.count)")
                        .font(.caption.monospacedDigit().bold()).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(.trailing, (homeInsets?.trailing ?? 0) + 14)
                        .padding(.top, homeInsets.map { $0.top + 60 } ?? 14)
                        .allowsHitTesting(false)
                }
            }
        }
        .background(.black)
        .clipped()
        .onChange(of: selectedID) { _, id in selectionChanged?(id) }
        .onChange(of: post.items.map(\.id)) { _, ids in
            if !ids.contains(selectedID) { selectedID = post.messageID }
        }
    }

    @ViewBuilder
    private func slide(_ item: Media, current: Bool) -> some View {
        let focused = active && current
        ZStack(alignment: .bottom) {
            MediaBackdrop(media: item, usePhoto: focused && item.kind == .image && !item.hasThumb)
            if !focused {
                if item.kind == .image || item.hasThumb {
                    RemoteImage(source: .thumbnail(item.id, .large),
                                mode: item.kind == .video && homeInsets != nil ? .fill : .fit)
                }
            } else if item.kind == .image {
                if zoomable {
                    RemoteImage(source: .photo(item.id), zoomable: true)
                } else {
                    RemoteImage(source: .photo(item.id), mode: .fit)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2, perform: doubleTap)
                }
            } else {
                PlayerView(media: item, mayPlay: allowPlayback && scenePhase == .active,
                           homeInsets: homeInsets,
                           doubleTap: doubleTap).id(item.id)
            }
            if let homeInsets, !focused || item.kind == .image {
                homeInsets.shade
            }
        }
    }
}
