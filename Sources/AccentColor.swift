import AppKit

struct AccentColor: Equatable {
    static let storageKey = "activeIconColor.v1"
    static let defaultColor = AccentColor(hex: "E99A23")!
    static let presets: [(name: String, color: AccentColor)] = [
        ("琥珀", defaultColor), ("珊瑚", AccentColor(hex: "F06B65")!),
        ("绿色", AccentColor(hex: "46B981")!), ("蓝色", AccentColor(hex: "519CF0")!),
        ("紫色", AccentColor(hex: "B18AE8")!)
    ]

    let hex: String

    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.utf8.count == 6,
              value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        self.hex = "#" + value.uppercased()
    }

    var nsColor: NSColor {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    static func load(from defaults: UserDefaults = .standard) -> AccentColor {
        defaults.string(forKey: storageKey).flatMap { AccentColor(hex: $0) } ?? defaultColor
    }

    func save(to defaults: UserDefaults = .standard) { defaults.set(hex, forKey: Self.storageKey) }
}

extension WorkMode {
    var title: String {
        switch self {
        case .off: return "关闭"
        case .on: return "开启"
        case .auto: return "自动"
        }
    }

    func symbolName(enabled: Bool) -> String {
        switch self {
        case .off: return "moon.fill"
        case .on: return "sun.max.fill"
        case .auto: return enabled ? "a.circle.fill" : "a.circle"
        }
    }

    func tintColor(accent: AccentColor) -> NSColor {
        switch self {
        case .off: return NSColor(srgbRed: 0.55, green: 0.55, blue: 0.55, alpha: 1)
        case .on: return accent.nsColor
        case .auto: return .systemBlue
        }
    }

    func symbol(enabled: Bool, accent: AccentColor, pointSize: CGFloat? = nil) -> NSImage? {
        let tint = tintColor(accent: accent)
        // The filled A has separate foreground and background symbol layers.
        let palette: [NSColor] = self == .auto && enabled ? [.white, tint] : [tint]
        var configuration = NSImage.SymbolConfiguration(paletteColors: palette)
        if let pointSize {
            configuration = configuration.applying(.init(pointSize: pointSize, weight: .medium))
        }
        return NSImage(systemSymbolName: symbolName(enabled: enabled), accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }
}

enum StatusIcon {
    static func make(enabled: Bool, color: AccentColor) -> NSImage {
        make(mode: enabled ? .on : .off, enabled: enabled, color: color)
    }

    static func make(mode: WorkMode, enabled: Bool, color: AccentColor) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let symbol = mode.symbol(enabled: enabled, accent: color, pointSize: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            symbol?.draw(in: rect)
            return true
        }
        // Template images discard custom colors when drawn in the menu bar.
        image.isTemplate = false
        return image
    }
}
