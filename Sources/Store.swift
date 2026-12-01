import Foundation
import UIKit
import Combine

@MainActor
final class Store: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input: String = ""
    @Published var running = false
    @Published var wdaReady = false
    @Published var cfg: Config = Config.load()
    /// 执行态的柔光条透明度：0 = 完全消失，1 = 完全显现。所有切换都走 withAnimation。
    @Published var glow: Double = 0
    @Published var glowText: String = ""

    /// 常驻客户端：整条生命周期只建一次 session。
    /// 频繁建/删 session 会让系统的 Automation 灰罩一闪一闪，这是闪烁的唯一来源。
    private var client = WDAClient(base: Config.load().wdaURL)
    private var task: Task<Void, Never>?
    private var warm: Task<Void, Never>?

    init() {
        refreshStatus()
        warmUp()
    }

    /// 空闲时只 ping /status，不建 session、不触发任何 UI 测试事件 —— 屏幕不会因此变灰。
    func warmUp() {
        warm?.cancel()
        warm = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self else { return }
                if !self.running {
                    let st = await self.client.status()
                    let v = st["value"] as? [String: Any]
                    let ready = (v?["ready"] as? Bool) ?? false
                    if ready != self.wdaReady {
                        await MainActor.run { self.wdaReady = ready }
                    }
                }
            }
        }
    }

    /// 柔光条：0.35 秒淡入 / 淡出，绝不做瞬时跳变
    private func showGlow(_ text: String) {
        glowText = text
        withAnimation(.easeInOut(duration: 0.35)) { glow = 1 }
    }

    private func hideGlow() {
        withAnimation(.easeInOut(duration: 0.45)) { glow = 0 }
    }

    func saveConfig() {
        cfg.save()
        // 只有换地址才重建；重建会让系统灰罩重新闪一次，所以设成最低频率
        if client.base != cfg.wdaURL {
            client = WDAClient(base: cfg.wdaURL)
        }
    }

    func refreshStatus() {
        Task {
            var c = WDAClient(base: cfg.wdaURL)
            let st = await c.status()
            let v = st["value"] as? [String: Any]
            self.wdaReady = (v?["ready"] as? Bool) ?? false
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        running = false
        push(.agent, "已停止")
    }

    private func push(_ role: ChatMessage.Role, _ text: String, image: UIImage? = nil) {
        messages.append(ChatMessage(role: role, text: text, image: image))
    }

    func send() {
        let goal = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty, !running else { return }
        input = ""
        push(.user, goal)
        running = true
        task = Task { await run(goal: goal) }
    }

    private func run(goal: String) async {
        defer {
            running = false
            hideGlow()
        }

        guard !cfg.llmKey.isEmpty else {
            push(.error, "还没填 API Key，去「设置」里配置")
            return
        }
        let st = await client.status()
        let v = st["value"] as? [String: Any]
        guard (v?["ready"] as? Bool) == true else {
            push(.error, "WebDriverAgent 没就绪。回主屏点一次 WebDriverAgentRunner 图标，看到 Automation Running 横幅再回来")
            wdaReady = false
            return
        }
        wdaReady = true

        var history: [String] = []
        let brain = LLM(cfg: cfg)

        for step in 1...max(1, cfg.maxSteps) {
            if Task.isCancelled { return }
            var jpeg = Data()
            do {
                jpeg = try await client.screenshotJPEG()
            } catch {
                push(.error, "第 \(step) 步截图失败：\(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            if step == 1, let img = UIImage(data: jpeg) { push(.agent, "开始执行", image: img) }

            let raw: String
            do {
                raw = try await brain.decide(goal: goal, jpeg: jpeg, history: history)
            } catch {
                push(.error, "模型调用失败：\(error.localizedDescription)")
                return
            }
            guard let action = Self.parseJSON(raw) else {
                history.append("(无效输出)")
                continue
            }
            let kind = (action["action"] as? String ?? "").lowercased()
            if kind == "done" {
                push(.agent, "完成：" + (action["result"] as? String ?? ""))
                return
            }
            showGlow("第 \(step) 步 · \(kind)")
            let desc = await perform(kind: kind, action: action)
            history.append(desc)
            push(.action, "第 \(step) 步 · \(desc)")
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
        push(.agent, "达到最大步数，先停一下")
    }

    private func perform(kind: String, action: [String: Any]) async -> String {
        func intVal(_ k: String) -> Int {
            if let i = action[k] as? Int { return i }
            if let d = action[k] as? Double { return Int(d) }
            if let s = action[k] as? String, let i = Int(s) { return i }
            return 0
        }
        do {
            switch kind {
            case "tap":
                try await client.tap(x: intVal("x"), y: intVal("y"))
                return "tap(\(intVal("x")),\(intVal("y")))"
            case "tap_text", "click_text":
                let t = action["text"] as? String ?? ""
                let ok = try await client.tapText(t)
                return ok ? "tap_text(\(t))" : "tap_text(\(t)) 没找到"
            case "swipe":
                try await client.swipe(intVal("x1"), intVal("y1"), intVal("x2"), intVal("y2"))
                return "swipe"
            case "type":
                let t = action["text"] as? String ?? ""
                try await client.typeText(t)
                return "type(\(t.prefix(20)))"
            case "key":
                let n = (action["name"] as? String ?? "return").lowercased()
                if n == "home" {
                    try await client.swipe(cfg.screenW / 2, cfg.screenH - 10, cfg.screenW / 2, cfg.screenH / 2)
                } else {
                    _ = try? await client.tapText("return")
                }
                return "key(\(n))"
            case "launch":
                try await client.launch(action["bundle"] as? String ?? "")
                return "launch"
            case "wait":
                try await Task.sleep(nanoseconds: UInt64(max(300, intVal("ms"))) * 1_000_000)
                return "wait"
            default:
                return "noop(\(kind))"
            }
        } catch {
            return "动作失败：\(error.localizedDescription)"
        }
    }

    static func parseJSON(_ text: String) -> [String: Any]? {
        var t = text
        if let r = t.range(of: "```") {
            t = String(t[r.upperBound...])
            if t.hasPrefix("json") { t = String(t.dropFirst(4)) }
            if let r2 = t.range(of: "```") { t = String(t[..<r2.lowerBound]) }
        }
        guard let i = t.firstIndex(of: "{"), let j = t.lastIndex(of: "}"), i < j else { return nil }
        let sub = String(t[i...j])
        return (try? JSONSerialization.jsonObject(with: Data(sub.utf8))) as? [String: Any]
    }
}
