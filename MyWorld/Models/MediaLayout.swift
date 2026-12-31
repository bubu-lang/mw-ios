import Foundation

struct AlbumGridLayout {
    static let columns = 3
    static let spacing: CGFloat = 2
    private static let limit = 9
    let visibleCount: Int
    let overflow: Int

    init(count: Int) {
        let total = max(0, count)
        visibleCount = min(total, Self.limit)
        overflow = total - visibleCount
    }

    var rowCount: Int { (visibleCount + Self.columns - 1) / Self.columns }

    func indices(inRow row: Int) -> Range<Int> {
        guard row >= 0, row < rowCount else { return 0..<0 }
        let first = row * Self.columns
        return first..<min(first + Self.columns, visibleCount)
    }

    func extraCount(at index: Int) -> Int {
        index == Self.limit - 1 ? overflow : 0
    }
}

struct HomeInsets {
    let top: CGFloat
    let bottom: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
}

enum MediaLayout {
    // The blurred layer fills the entire viewport. Keep the sharp foreground
    // between the status area and the tab bar, including very tall originals.
    static func foreground(_ source: CGSize?, in viewport: CGSize, insets: HomeInsets?) -> CGRect {
        let x = insets?.leading ?? 0
        let y = insets?.top ?? 0
        let bounds = CGSize(width: max(0, viewport.width - x - (insets?.trailing ?? 0)),
                            height: max(0, viewport.height - y - (insets?.bottom ?? 0)))
        let size = source.map { aspectFit($0, in: bounds) } ?? bounds
        return CGRect(x: x + (bounds.width - size.width) / 2,
                      y: y + (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    static func aspectFit(_ source: CGSize, in bounds: CGSize) -> CGSize {
        guard source.width > 0, source.height > 0, bounds.width > 0, bounds.height > 0,
              source.width.isFinite, source.height.isFinite,
              bounds.width.isFinite, bounds.height.isFinite else { return .zero }
        let scale = min(bounds.width / source.width, bounds.height / source.height)
        return CGSize(width: source.width * scale, height: source.height * scale)
    }

    static func previewRatio(for media: Media, imageSize: CGSize? = nil) -> CGFloat {
        if media.width > 0, media.height > 0 { return media.ratio }
        guard let imageSize, imageSize.width > 0, imageSize.height > 0 else { return 1 }
        return imageSize.width / imageSize.height
    }
}

struct CommentLayout {
    let card: CGSize
    let panelTop: CGFloat
    let panelHeight: CGFloat
    var compact: Bool { panelHeight < 218 }

    // SwiftUI has already subtracted the keyboard and system bars. On short
    // screens let the header scroll so the emoji row and text input stay pinned.
    init(available: CGSize, ratio: CGFloat, editing: Bool = false) {
        let height = max(0, available.height)
        let minimum: CGFloat = editing ? 152 : 204
        panelTop = min(height * (editing ? 0.50 : 0.44), max(height * 0.22, height - minimum))
        panelHeight = height - panelTop
        card = MediaLayout.aspectFit(CGSize(width: ratio.isFinite && ratio > 0 ? ratio : 1, height: 1),
                                     in: CGSize(width: max(0, available.width - 24),
                                                height: max(0, panelTop - 16)))
    }
}
