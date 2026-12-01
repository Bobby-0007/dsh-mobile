import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("大脑")
                        Field(label: "Base URL", text: $store.cfg.llmBase, placeholder: "https://api.openai.com/v1")
                        Field(label: "API Key", text: $store.cfg.llmKey, placeholder: "sk-", secure: true)
                        Field(label: "模型", text: $store.cfg.model, placeholder: "gpt-4o")
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("手和眼")
                        Field(label: "WDA 地址", text: $store.cfg.wdaURL, placeholder: "http://127.0.0.1:8100")
                        HStack {
                            Text("屏幕").font(.system(size: 13, design: .rounded)).foregroundStyle(Palette.inkSoft)
                            Spacer()
                            Text("\(store.cfg.screenW) × \(store.cfg.screenH)")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                        }
                        HStack {
                            Text("最大步数").font(.system(size: 13, design: .rounded)).foregroundStyle(Palette.inkSoft)
                            Spacer()
                            Stepper("\(store.cfg.maxSteps)", value: $store.cfg.maxSteps, in: 5...200)
                                .font(.system(size: 14, design: .monospaced))
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("文件")
                        Text("Documents 已对「文件」App 开放，可以从这里导入/导出脚本与配置。")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Palette.inkSoft)
                        Button("打开「文件」中的 DSH 文件夹") {
                            if let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
                               let shared = URL(string: "shareddocuments://" + u.path) {
                                UIApplication.shared.open(shared)
                            }
                        }
                        .buttonStyle(PlainButtonStyle2())
                    }
                }

                HStack(spacing: 12) {
                    Button(saved ? "已保存" : "保存设置") {
                        store.saveConfig()
                        saved = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { saved = false }
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button("检测 WDA") { store.refreshStatus() }
                        .buttonStyle(PlainButtonStyle2())

                    Spacer()
                    Circle().fill(store.wdaReady ? Palette.ok : Palette.warn).frame(width: 8, height: 8)
                    Text(store.wdaReady ? "就绪" : "未连接")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                }
                .padding(.top, 4)
            }
            .padding(20)
        }
    }
}

struct SectionTitle: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View {
        Text(t)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Palette.inkSoft)
            .textCase(.uppercase)
            .kerning(0.6)
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var secure: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.system(size: 15, design: .rounded))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.bg))
        }
    }
}
