import SwiftUI

struct Composer: View {
    let placeholder: String
    let focus: FocusState<Bool>.Binding
    let send: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(1...5)
                .focused(focus)
                .padding(.vertical, 10).padding(.horizontal, 14)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
            Button {
                guard let body = text.nonEmpty else { return }
                send(body)
                text = ""
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 34)).frame(minWidth: 40, minHeight: 40)
            }
            .disabled(text.trimmed.isEmpty)
            .accessibilityLabel("发送")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }
}
