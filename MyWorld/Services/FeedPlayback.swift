import AVFoundation
import Foundation
import Observation

// The same message can occur in both feeds. An album can also change covers on refresh.
struct HomeWindow: Equatable {
    struct Cover: Equatable {
        let postID: String
        let id: Int
        let kind: MediaKind
        let hasThumb: Bool
        let following: Bool
        let revision: Int

        init(_ post: Post, following: Bool, revision: Int) {
            postID = post.id
            id = post.cover.id
            kind = post.cover.kind
            hasThumb = post.cover.hasThumb
            self.following = following
            self.revision = revision
        }
    }

    let focus: Cover
    let next: Cover?

    init?(_ posts: [Post], position: String?, following: Bool, revision: Int) {
        guard let key = position ?? posts.first?.id,
              let index = posts.firstIndex(where: { $0.id == key }) else { return nil }
        focus = Cover(posts[index], following: following, revision: revision)
        next = posts.dropFirst(index + 1).first.map {
            Cover($0, following: following, revision: revision)
        }
    }
}

@MainActor
@Observable
final class FeedPlayback {
    // Only one player can own sound, including during a change of WorldStore.
    private static weak var audible: AVPlayer?
    @ObservationIgnored private var spare: (target: HomeWindow.Cover, player: AVPlayer)?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var owner: UUID?
    private(set) var buffering = false
    private(set) var ready: ImageSource?

    static let seekTolerance = CMTime(seconds: 0.5, preferredTimescale: 600)

    static func makePlayer(item: AVPlayerItem) -> AVPlayer {
        item.preferredForwardBufferDuration = 6
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = true
        silence(player)
        player.replaceCurrentItem(with: item)
        return player
    }

    private static func silence(_ player: AVPlayer) {
        player.isMuted = true
        player.volume = 0
        player.pause()
    }

    // SwiftUI may deliver the new focus before the old card disappears, or vice versa.
    // Reconcile immediately, then debounce only the creation of new work.
    func reconcile(_ window: HomeWindow?, owner: UUID) -> HomeWindow? {
        if self.owner != owner { evict() }
        self.owner = owner
        cancelPreparation()
        guard let window, !buffering else { evict(); return nil }
        if spare?.target != window.focus && spare?.target != window.next { evict() }
        return window.next != nil || spare != nil ? window : nil
    }

    func schedule(_ window: HomeWindow?, owner: UUID, client: ArchiveClient, images: ImagePipeline) {
        guard let window = reconcile(window, owner: owner) else { return }
        preparation = Task(priority: .utility) { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(180))
                try Task.checkCancellation()
                guard let self, !self.buffering else { return }
                if let current = Self.audible, current.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    self.update(current)
                    return
                }
                // A restored album may have selected an item other than its cover.
                if self.spare?.target == window.focus { self.evict() }
                guard let target = window.next else { return }
                let source: ImageSource
                if target.kind == .image {
                    source = .photo(target.id)
                } else {
                    if self.spare == nil {
                        let item = AVPlayerItem(asset: try client.asset(for: target.id))
                        self.stage(item, for: target)
                    }
                    guard try await self.preroll(target), target.hasThumb else { return }
                    source = .thumbnail(target.id, .large)
                }
                try Task.checkCancellation()
                _ = try await images.image(for: source, prefetch: true)
                try Task.checkCancellation()
                self.ready = source
            } catch {
                // A visible view retries a miss. Cancelled work no longer owns the slot.
            }
        }
    }

    @discardableResult
    func stage(_ item: AVPlayerItem, for target: HomeWindow.Cover) -> AVPlayer {
        evict()
        let player = Self.makePlayer(item: item)
        spare = (target, player)
        return player
    }

    private func preroll(_ target: HomeWindow.Cover) async throws -> Bool {
        guard let spare, spare.target == target else { return false }
        let player = spare.player
        // Both objects must be ready and the rate must be zero before preroll.
        for _ in 0..<150 {
            try Task.checkCancellation()
            guard self.spare?.player === player, !buffering else { return false }
            if player.status == .failed || player.currentItem?.status == .failed { break }
            if player.status == .readyToPlay && player.currentItem?.status == .readyToPlay {
                guard player.rate == 0, player.isMuted else { break }
                player.preroll(atRate: 1) { _ in }
                return true
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        if self.spare?.player === player { evict() }
        return false
    }

    private func cancelPreparation() {
        preparation?.cancel()
        preparation = nil
        ready = nil
    }

    func discard(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        cancelPreparation()
        evict()
    }

    private func evict() {
        guard let spare else { return }
        self.spare = nil
        Self.unload(spare.player)
    }

    private static func unload(_ player: AVPlayer) {
        silence(player)
        player.cancelPendingPrerolls()
        player.currentItem?.cancelPendingSeeks()
        let asset = player.currentItem?.asset
        player.replaceCurrentItem(with: nil)
        asset?.cancelLoading()
    }

    func take(_ target: HomeWindow.Cover?, mediaID: Int) -> AVPlayer? {
        guard let target, target.id == mediaID, let spare, spare.target == target else { return nil }
        self.spare = nil
        spare.player.cancelPendingPrerolls()
        return spare.player
    }

    func acquire(_ target: HomeWindow.Cover?, mediaID: Int, client: ArchiveClient) throws -> AVPlayer {
        if let player = take(target, mediaID: mediaID) {
            if player.status != .failed, let item = player.currentItem, item.status != .failed {
                return player
            }
            Self.unload(player)
        }
        let asset = try client.asset(for: mediaID)
        return Self.makePlayer(item: AVPlayerItem(asset: asset))
    }

    func activate(_ player: AVPlayer) {
        if let old = Self.audible, old !== player { Self.silence(old) }
        Self.audible = player
        resume(player)
    }

    func owns(_ player: AVPlayer) -> Bool { Self.audible === player }

    func resume(_ player: AVPlayer) {
        guard owns(player) else { return }
        player.volume = 1
        player.isMuted = false
        player.play()
        update(player)
    }

    func pause(_ player: AVPlayer) {
        Self.silence(player)
        if owns(player) { buffering = false }
    }

    func update(_ player: AVPlayer) {
        guard owns(player) else { return }
        let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        guard waiting != buffering else { return }
        buffering = waiting
        if waiting {
            cancelPreparation()
            evict()
        }
    }

    func release(_ player: AVPlayer) {
        if owns(player) {
            Self.audible = nil
            buffering = false
        }
        Self.unload(player)
    }
}
