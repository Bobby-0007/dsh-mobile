import SwiftUI
import WebKit

struct BrowserView: View {
    @State private var urlText: String = "https://cn.bing.com"
    @State private var goURL: URL? = URL(string: "https://cn.bing.com")

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("输入网址或搜索", text: $urlText)
                    .font(.system(size: 15, design: .rounded))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.card)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Palette.hairline, lineWidth: 1)))
                    .onSubmit { navigate() }
                Button("前往") { navigate() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            WebView(url: $goURL)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Palette.hairline, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }

    private func navigate() {
        var t = urlText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if !t.contains("://") {
            if t.contains(".") && !t.contains(" ") {
                t = "https://" + t
            } else {
                t = "https://cn.bing.com/search?q=" + (t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t)
            }
        }
        goURL = URL(string: t)
    }
}

struct WebView: UIViewRepresentable {
    @Binding var url: URL?

    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView()
        v.allowsBackForwardNavigationGestures = true
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        guard let u = url, v.url != u else { return }
        v.load(URLRequest(url: u))
    }
}
