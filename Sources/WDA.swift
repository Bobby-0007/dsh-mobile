import Foundation
import UIKit

// MARK: - 配置

struct Config: Codable {
    var wdaURL: String = "http://127.0.0.1:8100"
    var llmBase: String = "https://api.openai.com/v1"
    var llmKey: String = ""
    var model: String = "gpt-4o"
    var maxSteps: Int = 30
    var screenW: Int = 1366
    var screenH: Int = 1024

    static let key = "dsh.config"

    static func load() -> Config {
        guard let data = UserDefaults.standard.data(forKey: Config.key),
              let c = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return c
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(d, forKey: Config.key)
        }
    }
}

// MARK: - 消息

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, agent, action, error }
    let id = UUID()
    var role: Role
    var text: String
    var image: UIImage? = nil
}

// MARK: - WDA 客户端

enum WDAError: Error { case badURL, http(Int), decode }

struct WDAClient {
    var base: String
    private var sid: String?

    mutating func reset() { sid = nil }

    private func url(_ p: String) throws -> URL {
        guard let u = URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + p) else {
            throw WDAError.badURL
        }
        return u
    }

    private func request(_ p: String, method: String = "GET", body: [String: Any]? = nil) async throws -> [String: Any] {
        var r = URLRequest(url: try url(p))
        r.httpMethod = method
        r.timeoutInterval = 60
        if let b = body {
            r.httpBody = try JSONSerialization.data(withJSONObject: b)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code >= 400 { throw WDAError.http(code) }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return obj ?? [:]
    }

    mutating func status() async -> [String: Any] {
        (try? await request("/status")) ?? [:]
    }

    mutating func session() async throws -> String {
        if let s = sid { return s }
        let out = try await request("/session", method: "POST", body: [
            "capabilities": ["alwaysMatch": [
                "shouldWaitForQuiescence": false,
                "waitForIdleTimeout": 0,
                "newCommandTimeout": 86400,
                "screenshotQuality": 2
            ]]
        ])
        let v = out["value"] as? [String: Any]
        guard let s = v?["sessionId"] as? String else { throw WDAError.decode }
        sid = s
        return s
    }

    mutating func call(_ p: String, method: String = "GET", body: [String: Any]? = nil) async throws -> [String: Any] {
        let s = try await session()
        do {
            return try await request("/session/\(s)\(p)", method: method, body: body)
        } catch WDAError.http(404) {
            reset()
            let s2 = try await session()
            return try await request("/session/\(s2)\(p)", method: method, body: body)
        }
    }

    mutating func screenshotJPEG() async throws -> Data {
        let out = try await call("/screenshot")
        guard let b64 = out["value"] as? String, let d = Data(base64Encoded: b64) else {
            throw WDAError.decode
        }
        // PNG → 缩到 1024 宽再压 JPEG，省 token 也省流量
        guard let img = UIImage(data: d) else { throw WDAError.decode }
        let scale = min(1.0, 1024.0 / max(img.size.width, 1))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
        return small.jpegData(compressionQuality: 0.72) ?? d
    }

    mutating func tap(x: Int, y: Int) async throws {
        let a: [String: Any] = ["actions": [[
            "type": "pointer", "id": "finger1",
            "parameters": ["pointerType": "touch"],
            "actions": [
                ["type": "pointerMove", "duration": 0, "x": x, "y": y],
                ["type": "pointerDown", "button": 0],
                ["type": "pause", "duration": 90],
                ["type": "pointerUp", "button": 0]
            ]
        ]]]
        _ = try await call("/actions", method: "POST", body: a)
    }

    mutating func swipe(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int) async throws {
        var seq: [[String: Any]] = [
            ["type": "pointerMove", "duration": 0, "x": x1, "y": y1],
            ["type": "pointerDown", "button": 0],
            ["type": "pause", "duration": 40]
        ]
        let steps = 6
        for i in 1...steps {
            seq.append(["type": "pointerMove", "duration": 70,
                        "x": x1 + (x2 - x1) * i / steps,
                        "y": y1 + (y2 - y1) * i / steps])
        }
        seq.append(["type": "pointerUp", "button": 0])
        _ = try await call("/actions", method: "POST",
                           body: ["actions": [["type": "pointer", "id": "finger1",
                                               "parameters": ["pointerType": "touch"],
                                               "actions": seq]]])
    }

    mutating func typeText(_ text: String) async throws {
        // 先拿焦点元素直写（中文/emoji 都行），失败再退回按键
        if let out = try? await call("/element/active"),
           let v = out["value"] as? [String: Any],
           let eid = (v["ELEMENT"] as? String) ?? (v["element-6066-11e4-a52e-4f735466cecf"] as? String) {
            let ok = try? await call("/element/\(eid)/value", method: "POST",
                                     body: ["text": text, "value": Array(text).map { String($0) }])
            if ok != nil { return }
        }
        _ = try await call("/wda/keys", method: "POST", body: ["value": Array(text).map { String($0) }])
    }

    mutating func tapText(_ text: String) async throws -> Bool {
        let esc = text.replacingOccurrences(of: "'", with: "\\'")
        let pred = "label CONTAINS '\(esc)' OR name CONTAINS '\(esc)' OR value CONTAINS '\(esc)'"
        guard let out = try? await call("/element", method: "POST",
                                        body: ["using": "predicate string", "value": pred]),
              let v = out["value"] as? [String: Any],
              let eid = (v["ELEMENT"] as? String) ?? (v["element-6066-11e4-a52e-4f735466cecf"] as? String)
        else { return false }
        _ = try? await call("/element/\(eid)/click", method: "POST", body: [:])
        return true
    }

    mutating func launch(_ bundle: String) async throws {
        _ = try await call("/wda/apps/launch", method: "POST", body: ["bundleId": bundle])
    }
}

// MARK: - 大脑

struct LLM {
    var cfg: Config

    func decide(goal: String, jpeg: Data, history: [String]) async throws -> String {
        guard let u = URL(string: cfg.llmBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions") else {
            throw WDAError.badURL
        }
        let sys = """
        你是一个运行在 iPad 内部的 GUI agent。你能看到设备截图，通过工具点按、滑动、输入来完成任务。
        屏幕逻辑分辨率：\(cfg.screenW) x \(cfg.screenH)，左上角 (0,0)，x 向右，y 向下。
        每轮只输出一个 JSON 对象，不要任何其他文字、不要 markdown。可用动作：
        {"action":"tap","x":int,"y":int,"why":"..."}
        {"action":"tap_text","text":"界面文字","why":"..."}   // 优先用这个
        {"action":"swipe","x1":int,"y1":int,"x2":int,"y2":int}
        {"action":"type","text":"要输入的文本"}               // 先点中输入框；中英文都直接写
        {"action":"key","name":"return"|"home"}
        {"action":"launch","bundle":"com.apple.mobilenotes"}
        {"action":"wait","ms":1500}
        {"action":"done","result":"完成情况"}
        规则：一步一个动作；能用 tap_text 就别用坐标；找不到目标先滚动或等待；达成目标立刻 done。
        """
        var msgs: [[String: Any]] = [["role": "system", "content": sys]]
        if !history.isEmpty {
            msgs.append(["role": "assistant", "content": "已执行：" + history.suffix(10).joined(separator: " -> ")])
        }
        msgs.append(["role": "user", "content": [
            ["type": "text", "text": "任务：" + goal],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]
        ]])
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.timeoutInterval = 120
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer " + cfg.llmKey, forHTTPHeaderField: "Authorization")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": cfg.model, "messages": msgs, "temperature": 0, "max_tokens": 400
        ])
        let (data, _) = try await URLSession.shared.data(for: r)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String else {
            throw WDAError.decode
        }
        return content
    }
}
