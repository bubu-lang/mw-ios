import SwiftUI

extension HomeInsets {
    // Render below playback controls so the progress line stays bright.
    var shade: some View {
        LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
            .frame(height: 222 + bottom)
            .allowsHitTesting(false)
    }
}

@MainActor
struct MediaGallery: View {
    @Environment(\.scenePhase) private var scenePhase
    let post: Post
    let active: Bool
    let video: VideoSource
    @Binding var selectedID: Int?
    var allowPlayback = true
    var zoomable = false
    var homeInsets: HomeInsets?
    var homeCover: HomeWindow.Cover?
    let doubleTap: () -> Void

    var body: some View {
        Group {
            if post.count == 1 {
                slide(post.cover, current: true)
            } else {
                let current = post.media(withID: selectedID).id
                let page = post.items.firstIndex { $0.id == current } ?? 0
                TabView(selection: Binding<Int>(get: { post.media(withID: selectedID).id },
                                                set: { selectedID = $0 })) {
                    ForEach(post.items) { item in
                        slide(item, current: item.id == current).tag(item.id)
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
        .onChange(of: post.items.map(\.id)) { _, ids in
            if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
        }
    }

    @ViewBuilder
    private func slide(_ item: Media, current: Bool) -> some View {
        let focused = active && current
        ZStack(alignment: .bottom) {
            if item.kind != .image {
                MediaBackdrop(media: item, load: homeInsets == nil || focused,
                              width: homeInsets == nil ? .medium : .large)
            }
            // Keep one image view through focus changes. Inactive home pages are memory-only.
            if item.kind == .image, homeInsets != nil {
                RemoteImage(source: .photo(item.id), mode: .fit, blurredBackdrop: true,
                            homeInsets: homeInsets, load: focused,
                            mediaSize: CGSize(width: CGFloat(item.width), height: CGFloat(item.height)))
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture(count: 2).onEnded { _ in
                        if focused { doubleTap() }
                    })
            } else if !focused {
                if item.kind == .image || item.hasThumb {
                    RemoteImage(source: .thumbnail(item.id, .large), mode: .fit,
                                blurredBackdrop: item.kind == .image, homeInsets: homeInsets,
                                load: homeInsets == nil)
                }
            } else if item.kind == .image {
                if zoomable {
                    RemoteImage(source: .photo(item.id), zoomable: true, blurredBackdrop: true)
                } else {
                    RemoteImage(source: .photo(item.id), mode: .fit, blurredBackdrop: true,
                                homeInsets: homeInsets)
                        .contentShape(Rectangle())
                        .simultaneousGesture(TapGesture(count: 2).onEnded { _ in doubleTap() })
                }
            } else {
                PlayerView(media: item, mayPlay: allowPlayback && scenePhase == .active, video: video,
                           homeInsets: homeInsets, homeCover: homeCover,
                           doubleTap: doubleTap).id(item.id)
            }
            if let homeInsets, !focused || item.kind == .image {
                homeInsets.shade
            }
        }
    }
}
