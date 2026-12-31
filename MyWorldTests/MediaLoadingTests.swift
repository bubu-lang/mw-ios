import AVFoundation
import UIKit
import XCTest
@testable import MyWorld

final class MediaLoadingTests: XCTestCase {
    func testHomeWindowBoundariesAndAlbumCover() throws {
        let posts = Catalog(try Fixtures.archive()).posts
        func plan(_ list: [Post], _ position: String? = nil) -> HomeWindow? {
            HomeWindow(list, position: position, following: false, revision: 1)
        }
        XCTAssertNil(plan([]))
        XCTAssertNil(plan(posts, "removed"))
        XCTAssertEqual(plan(posts)?.focus.id, 6)
        XCTAssertEqual(plan(posts)?.next?.id, 7)
        XCTAssertEqual(plan(posts, posts[1].id)?.next?.id, 9)
        XCTAssertNil(plan(posts, posts[2].id)?.next)
        let reversed = Array(posts.reversed())
        let album = try XCTUnwrap(plan(reversed, posts[1].id)?.next)
        XCTAssertEqual(album.id, posts[0].cover.id)
        XCTAssertEqual(album.kind, .video)
    }

    func testFilterAndRefreshRecomputeNeighbors() throws {
        let catalog = Catalog(try Fixtures.archive())
        let posts = catalog.posts
        let filtered = catalog.feed(FeedQuery(topics: [1]), social: SocialState()).posts
        let all = HomeWindow(posts, position: nil, following: false, revision: 1)
        let following = HomeWindow(filtered, position: nil, following: true, revision: 1)
        XCTAssertEqual(all?.next?.id, 7)
        XCTAssertEqual(following?.next?.id, 9)
        XCTAssertNil(HomeWindow(filtered, position: posts[1].id, following: true, revision: 1))
        XCTAssertTrue(all != HomeWindow(posts, position: nil, following: true, revision: 1))
        XCTAssertTrue(all != HomeWindow(posts, position: nil, following: false, revision: 2))
    }

    func testOriginalCannotBeDowngradedOrShownOnAnotherPost() {
        let stages = ImageStages(.photo(7), home: true)
        let thumb = ImageSource.thumbnail(7, .large)
        XCTAssertEqual(stages.preview, thumb)
        XCTAssertTrue(stages.accepts(thumb, replacing: nil))
        XCTAssertTrue(stages.accepts(.photo(7), replacing: thumb))
        XCTAssertTrue(!stages.accepts(thumb, replacing: .photo(7)))
        XCTAssertTrue(!stages.accepts(.photo(8), replacing: nil))
        XCTAssertTrue(!stages.shows(.thumbnail(8, .large)))
        XCTAssertTrue(!stages.shows(nil))
        XCTAssertNil(ImageStages(.photo(7), home: false).preview)
        XCTAssertNil(ImageStages(thumb, home: true).preview)
    }

    func testCacheKeysAreStableAndIncludeWidth() {
        let paths: [ImageSource] = [.photo(7), .photo(8), .thumbnail(7, .small),
                                   .thumbnail(7, .medium), .thumbnail(7, .large)]
        let keys = paths.map(ImageDiskCache.key)
        XCTAssertEqual(Set(keys).count, paths.count)
        XCTAssertTrue(keys.allSatisfy { !$0.contains("/") && !$0.contains("?") })
        XCTAssertEqual(keys.first, "2f70686f746f2f37.img")
    }

    func testLRUOrderWithEqualAccessTimes() {
        let entries: [ImageDiskCache.Entry] = [
            .init(name: "b", bytes: 3, date: .distantPast),
            .init(name: "c", bytes: 1, date: .distantFuture),
            .init(name: "a", bytes: 2, date: .distantPast)
        ]
        XCTAssertEqual(ImageDiskCache.oldestFirst(entries).map(\.name), ["a", "b", "c"])
    }

    func testDiskReopenTouchEvictionAndCorruptDataRemoval() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = ImageDiskCache(directory: dir, capacity: 6)
        let bytes = Data([1, 2, 3])
        await disk.write(bytes, for: .photo(7))
        await disk.write(bytes, for: .photo(8))
        for id in [7, 8] {
            let file = dir.appendingPathComponent(ImageDiskCache.key(.photo(id)))
            let time = Date(timeIntervalSince1970: Double(id * 100))
            try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
        }
        let reopened = ImageDiskCache(directory: dir, capacity: 6)
        let hit = await reopened.read(.photo(7))
        XCTAssertEqual(hit, bytes)
        await reopened.write(bytes, for: .photo(9))
        let evicted = await reopened.read(.photo(8))
        XCTAssertNil(evicted)
        let invalid = try await ImagePipeline.diskImage(.photo(7), disk: reopened)
        XCTAssertNil(invalid)
        let removed = await reopened.read(.photo(7))
        XCTAssertNil(removed)
        let remaining = await reopened.read(.photo(9))
        XCTAssertEqual(remaining, bytes)
    }

    func testReplacingOneKeyDoesNotDoubleCountOrEvictOnOversize() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = ImageDiskCache(directory: dir, capacity: 4)
        await disk.write(Data([1, 2, 3]), for: .photo(7))
        await disk.write(Data([4]), for: .photo(7))
        await disk.write(Data([5, 6, 7]), for: .photo(8))
        await disk.write(Data(count: 5), for: .photo(9))
        let first = await disk.read(.photo(7))
        let second = await disk.read(.photo(8))
        let tooLarge = await disk.read(.photo(9))
        XCTAssertEqual(first, Data([4]))
        XCTAssertEqual(second, Data([5, 6, 7]))
        XCTAssertNil(tooLarge)
    }

    @MainActor
    func testLateResumeCannotUnmuteOldPlayer() async {
        let playback = FeedPlayback()
        let old = AVPlayer()
        let current = AVPlayer()
        playback.activate(old)
        playback.activate(current)
        playback.release(old)
        playback.resume(old)
        XCTAssertTrue(old.isMuted)
        XCTAssertEqual(old.volume, 0)
        XCTAssertEqual(old.rate, 0)
        XCTAssertTrue(!current.isMuted)
        XCTAssertEqual(current.volume, 1)
        playback.pause(current)
        XCTAssertTrue(current.isMuted)
        XCTAssertEqual(current.rate, 0)
        playback.resume(current)
        XCTAssertTrue(!current.isMuted)
        playback.release(current)
        XCTAssertTrue(current.isMuted)
        XCTAssertEqual(current.volume, 0)
        XCTAssertEqual(current.rate, 0)
        XCTAssertNil(current.currentItem)
    }
}

// The probe never opens a URL or needs a client credential. A bounded wait also makes
// cancellation bugs fail the test instead of hanging the entire suite.
private actor ImageProbe: ImageFetching {
    let bytes: Data
    private var blocked: Bool
    private var priority: ImagePriority?
    private(set) var calls = 0
    private(set) var cancelled = false

    init(_ bytes: Data, blocked: Bool = false) {
        self.bytes = bytes
        self.blocked = blocked
    }

    func imageData(_ source: ImageSource, priority: ImagePriority?) async throws -> Data {
        calls += 1
        self.priority = priority
        do {
            for _ in 0..<600 {
                if !blocked { return bytes }
                try await Task.sleep(for: .milliseconds(5))
            }
        } catch {
            cancelled = true
            throw error
        }
        throw ServiceFailure.network
    }

    func isForeground() async -> Bool {
        guard let priority else { return false }
        return !(await priority.prefetch)
    }

    func allowResponse() { blocked = false }
}

extension MediaLoadingTests {
    @MainActor
    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<300 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Timed out waiting for the image pipeline")
        throw ServiceFailure.network
    }

    func testForwardBackAndRefreshedAlbumKeepTheCorrectNeighbor() throws {
        var archive = try Fixtures.archive()
        let posts = Catalog(archive).posts
        func window(_ index: Int) throws -> HomeWindow {
            try XCTUnwrap(HomeWindow(posts, position: posts[index].id, following: false, revision: 1))
        }
        let first = try window(0)
        let second = try window(1)
        let last = try window(2)
        XCTAssertEqual(first.next, second.focus)
        XCTAssertEqual(second.next, last.focus)
        XCTAssertNil(last.next)
        XCTAssertEqual(try window(1).next, last.focus)
        XCTAssertEqual(try window(0).next, second.focus)
        archive.merge(try Fixtures.packet(#"{"deleted":[6]}"#))
        let updated = try XCTUnwrap(HomeWindow(Catalog(archive).posts, position: posts[0].id,
                                                following: false, revision: 2))
        XCTAssertEqual(first.focus.postID, updated.focus.postID)
        XCTAssertEqual(updated.focus.id, 8)
        XCTAssertEqual(updated.focus.kind, .image)
        XCTAssertTrue(first.focus != updated.focus)
    }

    @MainActor
    func testStandbyHandoffChecksFeedRevisionAndAlbumItem() async throws {
        let posts = Array(Catalog(try Fixtures.archive()).posts.reversed())
        let window = try XCTUnwrap(HomeWindow(posts, position: posts[1].id, following: false, revision: 1))
        let next = try XCTUnwrap(window.next)
        let focused = try XCTUnwrap(HomeWindow(posts, position: next.postID, following: false, revision: 1))
        let other = try XCTUnwrap(HomeWindow(posts, position: next.postID, following: true, revision: 1))
        let refresh = try XCTUnwrap(HomeWindow(posts, position: next.postID, following: false, revision: 2))
        let playback = FeedPlayback()
        let owner = UUID()
        _ = playback.reconcile(window, owner: owner)
        let item = AVPlayerItem(asset: AVMutableComposition())
        let player = playback.stage(item, for: next)
        XCTAssertTrue(player.isMuted)
        XCTAssertEqual(player.volume, 0)
        XCTAssertEqual(player.rate, 0)
        XCTAssertEqual(item.preferredForwardBufferDuration, 6)
        XCTAssertTrue(player.automaticallyWaitsToMinimizeStalling)
        XCTAssertEqual(FeedPlayback.seekTolerance.seconds, 0.5)
        _ = playback.reconcile(focused, owner: owner)
        XCTAssertNil(playback.take(other.focus, mediaID: next.id))
        XCTAssertNil(playback.take(refresh.focus, mediaID: next.id))
        XCTAssertNil(playback.take(focused.focus, mediaID: 8))
        XCTAssertTrue(playback.take(focused.focus, mediaID: next.id) === player)
        XCTAssertTrue(player.currentItem === item)
        XCTAssertNil(playback.take(focused.focus, mediaID: next.id))
        playback.discard(owner: owner)
        XCTAssertTrue(player.currentItem === item)
        playback.release(player)
        XCTAssertNil(player.currentItem)
    }

    @MainActor
    func testLateDisappearanceAndSkippingPastAStandby() async throws {
        let posts = Array(Catalog(try Fixtures.archive()).posts.reversed())
        let window = try XCTUnwrap(HomeWindow(posts, position: posts[1].id, following: false, revision: 1))
        let cover = try XCTUnwrap(window.next)
        let playback = FeedPlayback()
        let old = UUID()
        let new = UUID()
        _ = playback.reconcile(window, owner: old)
        let previous = playback.stage(AVPlayerItem(asset: AVMutableComposition()), for: cover)
        _ = playback.reconcile(window, owner: new)
        XCTAssertNil(previous.currentItem)
        let item = AVPlayerItem(asset: AVMutableComposition())
        let current = playback.stage(item, for: cover)
        playback.discard(owner: old)
        XCTAssertTrue(current.currentItem === item)
        let back = HomeWindow(posts, position: nil, following: false, revision: 1)
        _ = playback.reconcile(back, owner: new)
        XCTAssertNil(current.currentItem)
        XCTAssertTrue(current.isMuted)
        XCTAssertEqual(current.rate, 0)
    }

    func testProgressiveGeometrySurvivesRoundingAndReuse() {
        let stages = ImageStages(.photo(7), home: true)
        let media = CGSize(width: 4032, height: 3024)
        let small = CGSize(width: 640, height: 479)
        let full = CGSize(width: 4000, height: 3000)
        for hint in [media, .zero] {
            let first = stages.layoutSize(decoded: small, media: hint, replacing: nil, previous: nil)
            let second = stages.layoutSize(decoded: full, media: hint, replacing: stages.preview, previous: first)
            XCTAssertEqual(first, second)
        }
        let rotated = CGSize(width: 3024, height: 4032)
        XCTAssertEqual(stages.layoutSize(decoded: rotated, media: media,
                                         replacing: .photo(8), previous: media), rotated)
        let detail = ImageStages(.photo(7), home: false)
        XCTAssertEqual(detail.layoutSize(decoded: full, media: media,
                                         replacing: stages.preview, previous: small), full)
    }

    func testCorruptReaderCannotDeleteAConcurrentRepair() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = ImageDiskCache(directory: dir, capacity: 12)
        let original = Data([1, 1, 1])
        let repair = Data([2, 2, 2])
        await disk.write(original, for: .photo(7))
        let read = await disk.read(.photo(7))
        await disk.write(repair, for: .photo(7))
        await disk.removeCorrupt(.photo(7), matching: try XCTUnwrap(read))
        let kept = await disk.read(.photo(7))
        XCTAssertEqual(kept, repair)
        async let first: Void = disk.write(original, for: .photo(7))
        async let second: Void = disk.write(repair, for: .photo(7))
        async let during = disk.read(.photo(7))
        let (_, _, observed) = await (first, second, during)
        XCTAssertTrue(observed == original || observed == repair)
        let after = await disk.read(.photo(7))
        XCTAssertTrue(after == original || after == repair)
    }

    func testOversizedFileAtReopenAndMultipleLRUEvictions() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = ImageDiskCache(directory: dir, capacity: 10)
        await disk.write(Data(count: 9), for: .photo(7))
        let small = ImageDiskCache(directory: dir, capacity: 6)
        let oversized = await small.read(.photo(7))
        XCTAssertNil(oversized)
        XCTAssertTrue(!FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(ImageDiskCache.key(.photo(7))).path))
        for id in [7, 8, 9] { await small.write(Data(count: 2), for: .photo(id)) }
        await small.write(Data(count: 6), for: .photo(10))
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files, [ImageDiskCache.key(.photo(10))])
    }

    @MainActor
    func testCorruptHitRefetchesOnceAndSurvivesPipelineRecreation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = ImageDiskCache(directory: dir)
        await disk.write(Data([1, 2, 3]), for: .photo(7))
        let bytes = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 3)).pngData { _ in }
        let client = ImageProbe(bytes)
        let first = try await ImagePipeline(client: client, disk: disk).image(for: .photo(7))
        let fresh = ImagePipeline(client: client, disk: ImageDiskCache(directory: dir))
        let second = try await fresh.image(for: .photo(7))
        XCTAssertEqual(first.size, second.size)
        let calls = await client.calls
        XCTAssertEqual(calls, 1)
        let stored = await disk.read(.photo(7))
        XCTAssertEqual(stored, bytes)
    }

    @MainActor
    func testVisibleReaderPromotesAndSharesPrefetch() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 3)).pngData { _ in }
        let client = ImageProbe(bytes, blocked: true)
        let pipeline = ImagePipeline(client: client, disk: ImageDiskCache(directory: dir))
        let prefetch = Task { try await pipeline.image(for: .photo(7), prefetch: true) }
        try await waitUntil { await client.calls == 1 }
        let visible = Task { try await pipeline.image(for: .photo(7)) }
        try await waitUntil { await client.isForeground() }
        prefetch.cancel()
        do {
            _ = try await prefetch.value
            XCTFail("A cancelled reader returned an image")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        await client.allowResponse()
        _ = try await visible.value
        let calls = await client.calls
        let cancelled = await client.cancelled
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(!cancelled)
    }

    @MainActor
    func testOrphanedPrefetchCancelsUnderlyingTransfer() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let client = ImageProbe(Data(), blocked: true)
        let pipeline = ImagePipeline(client: client, disk: ImageDiskCache(directory: dir))
        let pending = Task { try await pipeline.image(for: .photo(7), prefetch: true) }
        try await waitUntil { await client.calls == 1 }
        pending.cancel()
        _ = try? await pending.value
        try await waitUntil { await client.cancelled }
        let cached = await pipeline.cached(.photo(7))
        XCTAssertNil(cached)
    }

    func testPromotionWorksBeforeAndAfterTaskCreation() async {
        // Suspended tasks let us inspect scheduling hints without starting a request.
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let early = ImagePriority(prefetch: true)
        await early.promote()
        let first = session.dataTask(with: url)
        await early.attach(first)
        XCTAssertEqual(first.priority, URLSessionTask.highPriority)
        let late = ImagePriority(prefetch: true)
        let second = session.dataTask(with: url)
        await late.attach(second)
        XCTAssertEqual(second.priority, URLSessionTask.lowPriority)
        await late.promote()
        XCTAssertEqual(second.priority, URLSessionTask.highPriority)
    }

    @MainActor
    func testCommentPresentationKeepsSoundOwnershipUntilAnotherSessionPlays() async throws {
        let post = try XCTUnwrap(Catalog(try Fixtures.archive()).posts.first)
        let video = VideoSource()
        let comments = CommentPresentation()
        let first = FeedPlayback()
        let second = FeedPlayback()
        let player = AVPlayer()
        let next = AVPlayer()
        video.attach(player, for: post.messageID)
        first.activate(player)
        comments.show(post, selectedID: post.messageID, video: video)
        XCTAssertTrue(comments.target?.video?.display(for: post.messageID)?.player === player)
        XCTAssertTrue(first.owns(player) && !player.isMuted)
        comments.dismiss()
        XCTAssertTrue(first.owns(player) && !player.isMuted)
        second.activate(next)
        first.resume(player)
        XCTAssertTrue(player.isMuted)
        XCTAssertEqual(player.rate, 0)
        first.release(player)
        XCTAssertTrue(second.owns(next) && !next.isMuted)
        second.release(next)
    }
}
