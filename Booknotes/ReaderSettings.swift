import Observation
import SwiftUI

enum PageTheme: String, CaseIterable, Identifiable {
    case light, sepia, dark

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var isDark: Bool { self == .dark }

    var background: Color {
        switch self {
        case .light: Color(red: 1, green: 1, blue: 1)
        case .sepia: Color(red: 0xF4 / 255, green: 0xEC / 255, blue: 0xD8 / 255)
        case .dark: Color(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1B / 255)
        }
    }

    var text: Color {
        switch self {
        case .light: Color(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1B / 255)
        case .sepia: Color(red: 0x43 / 255, green: 0x35 / 255, blue: 0x1F / 255)
        case .dark: Color(red: 0xD0 / 255, green: 0xD0 / 255, blue: 0xD0 / 255)
        }
    }
}

@MainActor
@Observable
final class ReaderSettings {
    static let fontSizes = 60...250
    static let maxNameLength = 40
    @ObservationIgnored private let defaults = UserDefaults.standard

    var fontSize: Int { didSet { defaults.set(fontSize, forKey: "font_size") } }
    var theme: PageTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    var shareName: String { didSet { defaults.set(shareName, forKey: "share_name") } }
    var sharing: Bool { didSet { defaults.set(sharing, forKey: "sharing") } }
    var sharedBooks: Set<String> { didSet { defaults.set(Array(sharedBooks), forKey: "shared_books") } }

    init() {
        fontSize = defaults.object(forKey: "font_size") as? Int ?? 110
        theme = defaults.string(forKey: "theme").flatMap(PageTheme.init(rawValue:)) ?? .dark
        shareName = defaults.string(forKey: "share_name") ?? ""
        sharing = defaults.bool(forKey: "sharing")
        sharedBooks = Set(defaults.stringArray(forKey: "shared_books") ?? [])
    }

    func changeFontSize(_ step: Int) {
        fontSize = min(max(fontSize + step, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
    }
}
