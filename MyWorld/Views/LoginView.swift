import SwiftUI

@MainActor
struct LoginView: View {
    @Environment(SessionController.self) private var session
    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [.ocean.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .center)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "globe.asia.australia.fill")
                        .font(.system(size: 58))
                        .foregroundStyle(Color.ocean.gradient)
                        .padding(.top, 74)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("我的世界").font(.largeTitle.bold())
                        Text("输入网站访问令牌，打开你的私人作品库。")
                            .foregroundStyle(.secondary)
                    }
                    SecureField("粘贴访问令牌", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit(connect)
                        .padding()
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
                        .disabled(session.connecting)
                    if let failure = session.failure {
                        Label(failure.message, systemImage: "exclamationmark.circle")
                            .font(.callout).foregroundStyle(.red)
                    }
                    Button(action: connect) {
                        HStack {
                            if session.connecting { ProgressView().tint(Color.onOcean) }
                            Text(session.connecting ? "正在连接…" : "进入我的世界").bold()
                        }
                        .foregroundStyle(Color.onOcean)
                        .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmed.isEmpty || session.connecting)
                    Label("令牌只保存在此设备的钥匙串中。", systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 460)
                .padding(28)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func connect() {
        guard !input.trimmed.isEmpty, !session.connecting else { return }
        focused = false
        let value = input
        Task {
            await session.connect(value)
            if session.failure == .forbidden { input = "" }
        }
    }
}
