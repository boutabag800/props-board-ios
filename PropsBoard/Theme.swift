import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// Colours ported from the web board's two themes: peach (light) and slate (dark).
enum Theme {
    private static func dyn(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }

    static let bg = dyn(0xFBD8C3, 0x0F1318)
    static let panel = dyn(0xFFFFFF, 0x171D25)
    static let line = dyn(0xEFB393, 0x263040)
    static let text = dyn(0x3B160B, 0xE6EBF2)
    static let mute = dyn(0x7A4A35, 0x8B97A8)
    static let accent = dyn(0xC2410C, 0x4CC38A)
    static let onAccent = dyn(0xFFFFFF, 0x04140C)
    static let bad = dyn(0xC41E3A, 0xF0585D)
    static let mid = dyn(0xD97706, 0xE8B84B)
    static let good = dyn(0x166534, 0x5FD896)
    static let ok = dyn(0x15803D, 0x2FA66A)
    static let fill = dyn(0x783C1E, 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.07)
    static let chip = dyn(0xFBE0CF, 0x1B232C)
    /// the dashed "line" drawn across charts
    static let rule = dyn(0x5B4BC4, 0xB3A4F5)
    static let gold = dyn(0x9A6B00, 0xFFD36B)
    static let star = Color(red: 0.96, green: 0.70, blue: 0.0)
    static let hiBg = Color(red: 76 / 255, green: 195 / 255, blue: 138 / 255).opacity(0.18)
    static let mdBg = Color(red: 232 / 255, green: 184 / 255, blue: 75 / 255).opacity(0.18)
    static let loBg = Color(red: 229 / 255, green: 72 / 255, blue: 77 / 255).opacity(0.15)
}

enum ThemePref: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct Card: ViewModifier {
    /// the corner of every card; a band drawn across a card's top edge follows it
    static let radius: CGFloat = 16
    var padding: CGFloat = 12
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Card.radius, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
    }
}

extension View {
    func card(_ padding: CGFloat = 12) -> some View { modifier(Card(padding: padding)) }
}

/// Hit-rate pill: green from 70%, amber from 50%, red below, the same cut-offs as the web board.
struct HitPill: View {
    let value: Double?
    var compact = false

    var body: some View {
        if let v = value {
            Text("\(Int(v.rounded()))%")
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .monospacedDigit()
                .padding(.horizontal, compact ? 6 : 8)
                .padding(.vertical, 3)
                .frame(minWidth: compact ? 38 : 46)
                .foregroundStyle(v >= 70 ? Theme.accent : v >= 50 ? Theme.mid : Theme.bad)
                .background(v >= 70 ? Theme.hiBg : v >= 50 ? Theme.mdBg : Theme.loBg, in: Capsule())
        } else {
            Text("–")
                .font(.system(size: 12, weight: .semibold))
                .frame(minWidth: compact ? 38 : 46)
                .foregroundStyle(Theme.mute)
        }
    }
}

/// Round initials badge, coloured from the player's name the same way the web board does it.
struct PlayerBadge: View {
    let name: String
    var size: CGFloat = 32

    private var initials: String {
        let skip: Set<String> = ["jr", "sr", "ii", "iii", "iv", "jr.", "sr."]
        let words = name.split(separator: " ").map(String.init).filter { !skip.contains($0.lowercased()) }
        let first = words.first?.prefix(1) ?? ""
        let last = words.count > 1 ? (words.last?.prefix(1) ?? "") : ""
        return (first + last).uppercased()
    }

    private var hue: Double {
        var h = 0
        for c in name.utf16 { h = (h * 31 + Int(c)) % 360 }
        return Double(h) / 360
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.36, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hue: hue, saturation: 0.62, brightness: 0.55), in: Circle())
            .accessibilityHidden(true)
    }
}

struct TagText: View {
    let text: String
    var color: Color = Theme.mute

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(0.6), lineWidth: 1))
    }
}

struct CardTitle: View {
    let text: String
    /// the round "i" at the right end of the row, when the card has an information card
    var info: InfoRef?

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.mute)
            .padding(.trailing, info == nil ? 0 : 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            // an overlay, so the button never makes the row taller
            .overlay(alignment: .trailing) {
                if let info { InfoButton(ref: info) }
            }
    }
}

/// Small cached remote image for team and league logos. Hides itself if the logo can't be loaded.
@MainActor
final class LogoCache {
    static let shared = LogoCache()
    private let cache = NSCache<NSURL, UIImage>()
    private var failed = Set<URL>()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let img = cache.object(forKey: url as NSURL) { return img }
        if failed.contains(url) { return nil }
        if let task = inflight[url] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { return nil }
            return img
        }
        inflight[url] = task
        let img = await task.value
        inflight[url] = nil
        if let img { cache.setObject(img, forKey: url as NSURL) } else { failed.insert(url) }
        return img
    }
}

struct LogoView: View {
    let url: URL?
    var size: CGFloat = 18
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
            } else if url != nil {
                Color.clear.frame(width: size, height: size)
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = LogoCache.shared.cached(url) { image = hit; return }
            image = await LogoCache.shared.load(url)
        }
        .accessibilityHidden(true)
    }
}
