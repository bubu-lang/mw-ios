import SwiftUI

extension Color {
    static let ocean = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0.22, green: 0.85, blue: 0.78, alpha: 1)
        }
        return UIColor(red: 0.0, green: 0.44, blue: 0.43, alpha: 1)
    })
    // Ocean is dark in light mode and light in dark mode.
    static let onOcean = Color(uiColor: .systemBackground)
    static let surface = Color(uiColor: .secondarySystemBackground)
}

struct Timestamp: View {
    let seconds: Int

    var body: some View {
        if seconds > 0 {
            let date = Date(timeIntervalSince1970: Double(seconds))
            Group {
                if Calendar.current.isDateInToday(date) {
                    Text(date, style: .time)
                } else {
                    Text(date, style: .date)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

struct UnreadBadge: View {
    let count: Int

    static func label(for count: Int) -> Text? {
        guard count > 0 else { return nil }
        return Text(count > 99 ? "99+" : String(count))
    }

    var body: some View {
        if let label = Self.label(for: count) {
            label
                .font(.caption2.bold()).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6).frame(minWidth: 19, minHeight: 19)
                .background(.red, in: Capsule())
                .accessibilityLabel("\(count) 条未读")
        }
    }
}

struct NoResults: View {
    var title = "还没有作品"
    var symbol = "photo.on.rectangle.angled"
    var hint = "下拉刷新，看看有没有新内容。"

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(hint))
            .frame(maxWidth: .infinity, minHeight: 230)
    }
}

extension Double {
    var playbackTime: String {
        guard isFinite, self > 0 else { return "0:00" }
        let seconds = Int(self)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
