import SwiftUI

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

struct PageBackgroundModifier: ViewModifier {
    @AppStorage("fx.bgColor") private var bgColor = "#FFFFFF"
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background((scheme == .dark ? Color.clear : Color(hex: bgColor)).ignoresSafeArea())
    }
}

extension View {
    func pageBackground() -> some View { modifier(PageBackgroundModifier()) }
}

enum ThemeBackground {
    static let presets: [(String, String)] = [
        ("米白", "#FAF7F2"),
        ("浅灰", "#F2F2F7"),
        ("浅蓝", "#F0F6FF"),
        ("浅粉", "#FFF3F5"),
        ("浅绿", "#F1FAF3")
    ]
}
