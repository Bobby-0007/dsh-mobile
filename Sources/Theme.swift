import SwiftUI

enum Palette {
    static let bg      = Color(red: 0.976, green: 0.976, blue: 0.980)   // #F9F9FA
    static let card    = Color.white
    static let ink     = Color(red: 0.113, green: 0.113, blue: 0.122)   // #1D1D1F
    static let inkSoft = Color(red: 0.557, green: 0.557, blue: 0.576)   // #8E8E93
    static let hairline = Color(red: 0.902, green: 0.902, blue: 0.910)
    static let accent  = Color(red: 0.0, green: 0.478, blue: 0.404)     // #007A67
    static let ok      = Color(red: 0.20, green: 0.72, blue: 0.45)
    static let warn    = Color(red: 0.93, green: 0.62, blue: 0.13)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Palette.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Palette.hairline, lineWidth: 1)
                    )
            )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Palette.ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.75 : 1))
            )
    }
}

struct PlainButtonStyle2: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Palette.hairline, lineWidth: 1)
                    )
            )
    }
}
