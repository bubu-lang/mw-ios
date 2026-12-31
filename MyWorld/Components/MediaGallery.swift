import SwiftUI

@MainActor
struct MediaGallery: View {
    @Environment(\.scenePhase) private var scenePhase
    let post: Post
    let active: Bool
    let allowPlayback: Bool
    let zoomable: Bool
    let doubleTap: () -> Void
    @State private var selectedID: Int

    init(post: Post, active: Bool, allowPlayback: Bool = true, zoomable: Bool = false,
         initialMessageID: Int? = nil,
         doubleTap: @escaping () -> Void = {}) {
        self.post = post
        self.active = active
        self.allowPlayback = allowPlayback
        self.zoomable = zoomable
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
                        .padding(.trailing, 14).padding(.top, zoomable ? 14 : 66)
                        .allowsHitTesting(false)
                }
            }
        }
        .background(.black)
        .clipped()
        .onChange(of: post.items.map(\.id)) { _, ids in
            if !ids.contains(selectedID) { selectedID = post.messageID }
        }
    }

    @ViewBuilder
    private func slide(_ item: Media, current: Bool) -> some View {
        let focused = active && current
        ZStack {
            MediaBackdrop(media: item)
            if !focused {
                CoverImage(media: item, width: .large)
            } else if item.kind == .image {
                if zoomable {
                    RemoteImage(source: .photo(item.id), zoomable: true)
                } else {
                    RemoteImage(source: .photo(item.id))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2, perform: doubleTap)
                }
            } else {
                PlayerView(media: item, mayPlay: allowPlayback && scenePhase == .active,
                           doubleTap: doubleTap).id(item.id)
            }
        }
    }
}
