import SwiftUI

@main
struct DSHMobileApp: App {
    @StateObject private var store = Store()

    init() {
        // 让 App 在后台不被立刻挂起（静音音轨，配合 Info.plist 的 audio 后台模式）
        KeepAlive.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.light)
                .onAppear { KeepAlive.shared.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var tab: Int = 0

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                Header(tab: $tab)
                Group {
                    switch tab {
                    case 0: ChatView()
                    case 1: BrowserView()
                    default: SettingsView()
                    }
                }
            }
        }
    }
}

struct Header: View {
    @Binding var tab: Int
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 10) {
            Text("DSH")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink)
            Circle()
                .fill(store.wdaReady ? Palette.ok : Palette.warn)
                .frame(width: 7, height: 7)
            Spacer()
            HStack(spacing: 4) {
                Pill(title: "对话", active: tab == 0) { tab = 0 }
                Pill(title: "网页", active: tab == 1) { tab = 1 }
                Pill(title: "设置", active: tab == 2) { tab = 2 }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Palette.bg)
    }
}

struct Pill: View {
    let title: String
    let active: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(title)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(active ? Palette.ink : Palette.inkSoft)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(active ? Palette.card : .clear)
                )
        }
        .buttonStyle(.plain)
    }
}
