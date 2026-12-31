import AVFoundation
import Combine
import CoreImage
import Observation
import SwiftUI

// The player and its time observers belong to PlayerView throughout the transition.
@MainActor
@Observable
final class VideoSource {
    private var mediaID: Int?
    private var display: VideoDisplay?
    private(set) var displaySize: CGSize?

    func display(for id: Int) -> VideoDisplay? {
        id == mediaID ? display : nil
    }

    func attach(_ player: AVPlayer, for id: Int) {
        if mediaID == id, display?.player === player { return }
        display = VideoDisplay(player: player)
        mediaID = id
        displaySize = nil
    }

    func updateSize(from owner: AVPlayer, size: CGSize) {
        guard display?.player === owner, size.width > 0, size.height > 0,
              size.width.isFinite, size.height.isFinite, size != displaySize else { return }
        displaySize = size
    }

    func detach(_ owner: AVPlayer) {
        guard display?.player === owner else { return }
        display = nil
        mediaID = nil
        displaySize = nil
    }
}

private final class PlayerSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
}

// Move one layer-backed view between two empty hosts. Updates from the underlying
// feed (including a comment count change) must never steal it back from the card.
@MainActor
final class VideoDisplay {
    let player: AVPlayer
    private let surface = PlayerSurface()
    private weak var original: UIView?
    private weak var card: UIView?

    init(player: AVPlayer) {
        self.player = player
        surface.isOpaque = false
        surface.isUserInteractionEnabled = false
        surface.backgroundColor = .clear
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.videoLayer?.videoGravity = .resizeAspect
        surface.videoLayer?.player = player
    }

    func mount(in host: UIView, isCard: Bool) {
        if isCard { card = host } else { original = host }
        moveSurface()
    }

    func unmount(from host: UIView) {
        if card === host { card = nil }
        if original === host { original = nil }
        moveSurface()
    }

    private func moveSurface() {
        guard let host = card ?? original else {
            surface.removeFromSuperview()
            return
        }
        guard surface.superview !== host else { return }
        host.addSubview(surface)
        surface.frame = host.bounds
    }
}

@MainActor
struct VideoSurface: UIViewRepresentable {
    let display: VideoDisplay
    var isCard = false

    final class Host: UIView {
        var display: VideoDisplay?
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.isUserInteractionEnabled = false
        return host
    }

    func updateUIView(_ host: Host, context: Context) {
        guard host.display !== display else { return }
        host.display?.unmount(from: host)
        host.display = display
        display.mount(in: host, isCard: isCard)
    }

    static func dismantleUIView(_ host: Host, coordinator: ()) {
        host.display?.unmount(from: host)
        host.display = nil
    }
}

// This view exists only for the current item in the visible album.
@MainActor
struct PlayerView: View {
    @Environment(WorldStore.self) private var store
    let media: Media
    let mayPlay: Bool
    let video: VideoSource
    var homeInsets: HomeInsets? = nil
    let doubleTap: () -> Void
    @State private var player: AVPlayer?
    @State private var paused = false
    @State private var waiting = true
    @State private var failed = false
    @State private var recorded = false
    @State private var position = 0.0
    @State private var duration = 0.0
    @State private var stalled = false
    @State private var playbackID = 0
    @State private var frameOutput: AVPlayerItemVideoOutput?
    @State private var backdrop: UIImage?
    private static let context = CIContext()
    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            if media.kind == .video {
                if let backdrop { BlurredImage(bitmap: backdrop) }
                if let display = video.display(for: media.id) {
                    GeometryReader { proxy in
                        let frame = MediaLayout.foreground(video.displaySize, in: proxy.size, insets: homeInsets)
                        VideoSurface(display: display)
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "waveform").font(.system(size: 78))
                    Text(media.title).font(.headline).lineLimit(2)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 42)
                .offset(y: -90)
            }
            Color.clear.contentShape(Rectangle())
                .simultaneousGesture(TapGesture(count: 2).exclusively(before: TapGesture())
                    .onEnded { gesture in
                        switch gesture {
                        case .first: doubleTap()
                        case .second: toggle()
                        }
                    })
                .accessibilityElement()
                .accessibilityLabel(paused ? "播放" : "暂停")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toggle() }
            if failed || stalled {
                Button(action: start) {
                    Label(failed ? "播放失败，重试" : "缓冲时间较长，重试", systemImage: "arrow.clockwise")
                        .padding(12).background(.black.opacity(0.65), in: Capsule())
                }.buttonStyle(.plain).foregroundStyle(.white)
            } else if paused {
                Image(systemName: "play.fill").font(.system(size: 40))
                    .foregroundStyle(.white).shadow(radius: 5)
                    .allowsHitTesting(false)
            } else if waiting {
                ProgressView().tint(.white).controlSize(.large).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let homeInsets { homeInsets.shade }
        }
        .overlay(alignment: .bottom) {
            if duration > 0 && !failed {
                PlaybackBar(position: position, duration: duration, seek: seek)
                    .padding(.bottom, homeInsets?.bottom ?? 0)
            }
        }
        .onAppear { if mayPlay && player == nil { start() } }
        .onChange(of: store.revision) { _, _ in
            if failed && mayPlay { start() }
        }
        .task(id: waiting && mayPlay && !paused && !failed ? playbackID : nil) {
            stalled = false
            guard waiting && mayPlay && !paused && !failed else { return }
            do {
                try await Task.sleep(for: .seconds(12))
                stalled = true
            } catch { return }
        }
        .onChange(of: mayPlay) { _, allowed in
            if !allowed {
                player?.pause()
            } else if player == nil {
                start()
            } else if !paused && !failed {
                player?.play()
            }
        }
        .onDisappear(perform: stop)
        .onReceive(clock) { _ in update() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .receive(on: RunLoop.main)) { note in
            guard let player, owns(note), !failed else { return }
            player.seek(to: .zero)
            if mayPlay && !paused { player.play() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)
            .receive(on: RunLoop.main)) { note in
            if owns(note) { fail() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemNewErrorLogEntry)
            .receive(on: RunLoop.main)) { note in
            if owns(note), forbidden { Task { await store.client.rejectPlayback() } }
        }
    }

    private func owns(_ note: Notification) -> Bool {
        guard let item = note.object as? AVPlayerItem else { return false }
        return item === player?.currentItem
    }

    private var forbidden: Bool {
        player?.currentItem?.errorLog()?.events.contains { $0.errorStatusCode == 403 } == true
    }

    private func start() {
        guard mayPlay else { return }
        stop()
        playbackID += 1
        paused = false
        waiting = true
        stalled = false
        failed = false
        recorded = false
        position = 0
        duration = media.duration
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback)
            try audio.setActive(true)
            let item = AVPlayerItem(asset: try store.client.asset(for: media.id))
            if media.kind == .video, homeInsets != nil, !media.hasThumb {
                // Sample the existing stream once. No second asset or network request.
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                item.add(output)
                frameOutput = output
            }
            let player = AVPlayer(playerItem: item)
            self.player = player
            if media.kind == .video { video.attach(player, for: media.id) }
            player.isMuted = false
            player.play()
        } catch {
            fail()
        }
    }

    private func stop() {
        if let player { video.detach(player) }
        frameOutput = nil
        backdrop = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func toggle() {
        guard let player, mayPlay && !failed else { return }
        paused.toggle()
        if paused { player.pause() } else { player.play() }
    }

    private func seek(_ seconds: Double) {
        position = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func update() {
        guard let player, let item = player.currentItem, !failed else { return }
        if item.status == .failed || player.status == .failed {
            fail()
            return
        }
        guard mayPlay else { return }
        let playing = player.timeControlStatus == .playing
        waiting = !playing && !paused
        if media.kind == .video {
            video.updateSize(from: player, size: item.presentationSize)
            if let frameOutput { captureBackdrop(item, output: frameOutput) }
        }
        if playing && !recorded {
            recorded = true
            store.change { $0.recordPlay(media.id) }
        }
        let total = item.duration.seconds
        if total.isFinite, total > 0 { duration = total }
        let current = item.currentTime().seconds
        if current.isFinite { position = max(0, current) }
    }

    private func captureBackdrop(_ item: AVPlayerItem, output: AVPlayerItemVideoOutput) {
        let time = item.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        let frame = CIImage(cvPixelBuffer: buffer)
        let scale = min(1, 416 / max(1, max(frame.extent.width, frame.extent.height)))
        let reduced = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if let image = Self.context.createCGImage(reduced, from: reduced.extent) {
            backdrop = UIImage(cgImage: image)
        }
        item.remove(output)
        frameOutput = nil
    }

    private func fail() {
        guard !failed else { return }
        failed = true
        player?.pause()
        if forbidden {
            Task { await store.client.rejectPlayback() }
        } else {
            Task { await store.client.checkPlaybackAccess(media.id) }
        }
    }
}

private struct PlaybackBar: View {
    let position: Double
    let duration: Double
    let seek: (Double) -> Void
    @GestureState private var scrub: Double? = nil

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let fraction = max(0, min(1, (scrub ?? position) / duration))
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(.black.opacity(0.48))
                Rectangle().fill(.white.opacity(0.32))
                Rectangle().fill(.white).frame(width: width * CGFloat(fraction))
            }
            .frame(height: scrub == nil ? 3 : 7)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .updating($scrub) { value, preview, _ in
                    preview = Double(min(1, max(0, value.location.x / width))) * duration
                }
                .onEnded { value in
                    seek(Double(min(1, max(0, value.location.x / width))) * duration)
                })
            .overlay(alignment: .bottom) {
                if let scrub {
                    Text("\(scrub.playbackTime) / \(duration.playbackTime)")
                        .font(.callout.monospacedDigit()).foregroundStyle(.white)
                        .padding(8).background(.black.opacity(0.65), in: Capsule())
                        .offset(y: -30)
                }
            }
        }
        .frame(height: 38)
        .accessibilityElement()
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(position.playbackTime) / \(duration.playbackTime)")
        .accessibilityAdjustableAction { direction in
            seek(min(duration, max(0, position + (direction == .increment ? 10 : -10))))
        }
    }
}
