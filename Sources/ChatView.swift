import SwiftUI

struct ChatView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.messages.isEmpty { emptyState }
                        ForEach(store.messages) { m in
                            Bubble(m: m).id(m.id)
                        }
                        Color.clear.frame(height: 8).id("bottom")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }
                .onChange(of: store.messages.count) { _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            composer
        }
        .overlay(alignment: .bottom) { glowPill }
    }

    /// 执行态柔光条：0.35s 淡入、0.45s 淡出，带轻微上浮，绝无跳变
    private var glowPill: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.65)
                .tint(.white)
            Text(store.glowText)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .background(Capsule().fill(Palette.ink))
        .shadow(color: .black.opacity(0.10 * store.glow), radius: 12, y: 4)
        .opacity(store.glow)
        .offset(y: -76 * store.glow)
        .allowsHitTesting(false)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("说一句话，它自己去做")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink)
            Text("例：打开备忘录新建一条笔记写「今天天气不错」")
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
            HStack(spacing: 8) {
                hint("打开设置把亮度调高")
                hint("截图看看现在什么界面")
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hint(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(Palette.inkSoft)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.card)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Palette.hairline, lineWidth: 1))
            )
    }

    private var composer: some View {
        VStack(spacing: 0) {
            Divider().overlay(Palette.hairline)
            HStack(spacing: 10) {
                TextField("要它做什么…", text: $store.input, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.system(size: 16, design: .rounded))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Palette.card)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Palette.hairline, lineWidth: 1))
                    )
                    .onSubmit { store.send() }

                if store.running {
                    Button("停止") { store.stop() }.buttonStyle(PlainButtonStyle2())
                } else {
                    Button("执行") { store.send() }.buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Palette.bg)
        }
    }
}

struct Bubble: View {
    let m: ChatMessage

    var body: some View {
        switch m.role {
        case .user:
            HStack {
                Spacer(minLength: 60)
                Text(m.text)
                    .font(.system(size: 16, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.ink))
            }
        case .agent:
            VStack(alignment: .leading, spacing: 10) {
                Text(m.text)
                    .font(.system(size: 16, design: .rounded))
                    .foregroundStyle(Palette.ink)
                if let img = m.image {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Palette.card)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Palette.hairline, lineWidth: 1))
            )
        case .action:
            HStack(spacing: 7) {
                Circle().fill(Palette.inkSoft.opacity(0.5)).frame(width: 5, height: 5)
                Text(m.text)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Palette.inkSoft)
            }
            .padding(.leading, 4)
        case .error:
            Text(m.text)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Color(red: 0.78, green: 0.24, blue: 0.22))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(red: 0.996, green: 0.95, blue: 0.95)))
        }
    }
}
