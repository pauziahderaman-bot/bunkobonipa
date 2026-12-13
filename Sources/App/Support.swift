import SwiftUI

enum Keys {
    static let catalogURL = "catalogURL"
    static let theme = "readerTheme"
    static let fontScale = "readerFontScale"
    static let lineHeight = "readerLineHeight"
    static let font = "readerFont"
}

enum Defaults {
    static let catalogURL = "https://bunkobon.moe/opds"
}

enum Theme {
    static func palette(_ name: String) -> (bg: String, fg: String, link: String) {
        switch name {
        case "dark":  return ("#121212", "#d6d6d6", "#8ab4f8")
        case "sepia": return ("#f4ecd8", "#4b3a2a", "#8a4b08")
        default:      return ("#ffffff", "#1c1c1e", "#0a58ca")
        }
    }

    static func fontCSS(_ name: String) -> String {
        switch name {
        case "sans":   return "-apple-system, 'Hiragino Sans', sans-serif"
        case "serif":  return "Georgia, 'Times New Roman', serif"
        case "mincho": return "'Hiragino Mincho ProN', 'Hiragino Mincho Pro', serif"
        default:       return ""
        }
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255.0,
                  green: Double((v >> 8) & 0xff) / 255.0,
                  blue: Double(v & 0xff) / 255.0)
    }
}
