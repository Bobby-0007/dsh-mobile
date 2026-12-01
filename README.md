# DSH Mobile（iOS 原生客户端）

白色圆角、Codex 风格的 iPad/iPhone App：聊天式下指令 → App 自己看屏幕、自己点，还能传文件、能上网。

---

## 先说三个硬事实

**1. 界面完全可做。** SwiftUI 写的原生 App，纯白、圆角、无边框卡片，和终端彻底告别。

**2. 灰屏和「Automation Running」横幅去不掉——除非放弃跨 App 点击。**
那个灰罩是 iOS 给 XCUITest 测试运行器的系统级提示，不是我们的代码画的。iOS 没有 Android 那种 Accessibility 服务，一个 App 想点另一个 App，全世界只有 XCUITest 这条路。所以：要能力就得忍这个提示。

**3. Windows 上编不出 ipa。** Swift 的 iOS 工具链只有 macOS 有。本项目的解法是：**GitHub Actions 免费 macOS 机器云编译**，产出未签名 ipa，你用自己的证书签。

---

## 云编译 → 拿 ipa（10 分钟）

1. 新建一个 GitHub 仓库（私有也行），把本目录全部推上去
2. 进 **Actions** → `build-ipa` → **Run workflow**
3. 等 3–5 分钟，在 run 页面底部下载 `DSH-unsigned-ipa`
4. 用你的签名工具（爱思助手 / 轻松签）签 `DSH-unsigned.ipa`，装到 iPad

免费额度：私有仓库每月 2000 分钟，macOS 按 10 倍计，够跑 **200 分钟**构建，一次只要 4 分钟左右。

---

## App 里有什么

| 页 | 功能 |
|---|---|
| **对话** | 输入一句人话 → App 循环截图 → 问模型 → 执行动作。实时显示每一步 |
| **网页** | 内置 WKWebView，能上网、能搜索 |
| **设置** | 填 Base URL / API Key / 模型 / WDA 地址 / 最大步数；一键检测 WDA |

**传文件**：Info.plist 已开 `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`，App 的 Documents 直接出现在系统「文件」App 里，拖进去拖出来都行；Finder / iTunes 文件共享也能用。

**后台不掉线**：`KeepAlive.swift` 播一条 0 音量的静音音轨，配合 `UIBackgroundModes = audio`，让 App 切到别的应用后不被挂起——这是 iOS 上让后台任务活下去唯一不需要越狱的办法。

---

## 它怎么点屏幕

App 自己是不能点别人的。所以架构是：

```
DSH App（聊天界面 + 大脑 + 循环）
   │  http://127.0.0.1:8100
   ▼
WebDriverAgentRunner（系统级触摸合成）
   ▼
任何 App
```

**WDA 仍需单独装**（你机器上已经有了）。App 直接连设备本机的 8100，不需要电脑、不需要 go-ios、不需要数据线。

App 启动后如果在设置里点「检测 WDA」显示未连接 → 回主屏点一次 `WebDriverAgentRunner` 图标，看到横幅再回来。

---

## 目录

```
ios-dsh-app/
├── project.yml                  # XcodeGen 工程描述
├── Sources/
│   ├── App.swift                # 入口 + 顶部导航
│   ├── Theme.swift              # 配色与圆角样式（纯白/墨黑/细描边）
│   ├── Store.swift              # 状态 + agent 循环
│   ├── WDA.swift                # WDA 客户端 + 模型调用
│   ├── ChatView.swift           # 对话界面
│   ├── SettingsView.swift       # 设置
│   ├── BrowserView.swift        # 内置浏览器
│   └── KeepAlive.swift          # 后台保活
└── .github/workflows/build.yml  # 云编译出 ipa
```

---

## 已知取舍

- iPhone 上跑，屏幕逻辑分辨率要改成对应值（如 iPhone 15 横屏 852×393 或竖屏 393×852）
- 模型必须支持图片输入
- 一步 10–30 秒，主要花在视觉推理；已把截图压到 1024 宽的 JPEG 来省时间
- WDA 崩溃后需要人工重点一次图标，App 里会有明确提示

## License

MIT
