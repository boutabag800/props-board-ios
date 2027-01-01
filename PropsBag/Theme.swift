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

/// The app's colors. The light set is the owner's peach palette (a photo of fifteen swatches, 2026-12-31), put to work
/// the way the Jamba app uses its own colors in the recording sent with it: a cream page, near-white cards edged with a
/// hairline, one loud color for the main buttons and the chosen tab, outlined buttons for everything secondary, and a
/// dark bar along the bottom. The dark set is the web board's slate, kept as a choice in Settings.
enum Theme {
    /// The palette as sampled from the photo: five colors, each with a lighter and a darker shade.
    enum Peach {
        static let cream: UInt32 = 0xFDFBEC, creamLight: UInt32 = 0xFCFCF4, creamDark: UInt32 = 0xF9F5DA
        static let tan: UInt32 = 0xE6BA9C, tanLight: UInt32 = 0xEED4BF, tanDark: UInt32 = 0xCE895F
        static let peach: UInt32 = 0xF8A973, peachLight: UInt32 = 0xF9C7A5, peachDark: UInt32 = 0xEF7036
        static let coral: UInt32 = 0xFC9673, coralLight: UInt32 = 0xFEBCA4, coralDark: UInt32 = 0xFC5833
        static let rust: UInt32 = 0xB3450B, rustLight: UInt32 = 0xD08762, rustDark: UInt32 = 0x7C1300
    }

    private static func dyn(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }

    /// The page: halfway between the palette's light peach (#F9C7A5) and its medium peach (#F8A973). Plain cream came
    /// first (the Jamba app's page is an off-white); the owner asked for more peach, then for "in between a light and a
    /// medium peach" (2026-12-31).
    static let bg = dyn(0xF9B88C, 0x0F1318)
    /// Cards and anything else that lies on the page: the palette's deeper cream (#F9F5DA) taken three tenths of the way
    /// to its light tan (#EED4BF). The near-white shade came first and read as plain white on the peach page; the owner
    /// asked for "light cream", then for that off-white "a little more off-white, leaning slightly more tanner"
    /// (2026-12-31). The text colors keep their contrast on it: the brown at 13 to 1, the rust ink at 4.7 to 1.
    static let panel = dyn(0xF6EBD2, 0x171D25)
    /// hairlines: the edge of a card or chip, dividers, the outline of a secondary button
    static let line = dyn(Peach.tan, 0x263040)
    /// The edge of every cream shape (a card, a chip, a pill, a small panel): the brown of the bar along the bottom.
    /// The owner asked for it (2026-12-31): "everything that's in cream can have the same brown border, and everything
    /// that's brown have the same cream border", the logo left alone and nothing drawn around wording. The slate
    /// theme keeps the hairline it had.
    static let edge = dyn(0x84431F, 0x263040)
    /// The edge of every dark shape (the bar along the bottom, a chosen chip or segment, a main button): the cards'
    /// cream. The slate theme draws none.
    static let rim = dyn(0xF6EBD2, 0x000000, darkAlpha: 0)
    /// how thick both edges are, everywhere
    static let edgeWidth: CGFloat = 1
    /// the theme's black and gray: a brown deep enough to read as black on cream, and a softer one for second lines
    static let text = dyn(0x3B160B, 0xE6EBF2)
    static let mute = dyn(0x7A4A35, 0x8B97A8)
    /// The highlight, for FILLS: the main buttons, the chosen chip or segment, the chosen tab's pill, check marks.
    /// A darker peach: halfway between the palette's darker peach (#EF7036) and its darker tan (#CE895F). The palette's
    /// vivid coral (#FC5833) came first, as the nearest thing to the Jamba app's orange; the owner asked for "that orange
    /// that's highlighting" to be "a darker peach color" (2026-12-31). It has to stay clearly darker than the page
    /// (`bg`), or a chosen chip on the page would look like a gap in the row.
    static let accent = dyn(0xDF7D4B, 0x4CC38A)
    /// The accent as INK: words and small icons that sit on the page or on a card (links, "Show More", a button drawn
    /// as plain words). The highlight is too light to read there; the palette's rust reads at 5.3 to 1 on cream.
    static let link = dyn(Peach.rust, 0x4CC38A)
    /// What is written on the highlight: the theme's deep brown, which reads at about 5.5 to 1 on the darker peach.
    /// (Cream, right for the vivid coral, would be about 2.7 to 1 here.)
    static let onAccent = dyn(0x3B160B, 0x04140C)
    static let bad = dyn(0xC41E3A, 0xF0585D)
    static let mid = dyn(0xD97706, 0xE8B84B)
    static let good = dyn(0x166534, 0x5FD896)
    static let ok = dyn(0x15803D, 0x2FA66A)
    /// a faint wash for rows, pale chips and dividers
    static let fill = dyn(Peach.rust, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.07)
    /// the soft fill of tracks, tiles and secondary pills: a step warmer than the cream card they sit on
    static let chip = dyn(Peach.tanLight, 0x1B232C)
    /// a warmer band for a section's heading box and other large tinted areas
    static let band = dyn(Peach.tanLight, 0x1B232C)
    /// The bar along the bottom and what is written on it. The palette's darkest shade (a deep red, #7C1300) came first;
    /// the owner asked for it "a little lighter, a little less red and more brownish" (2026-12-31): the rust column's
    /// hue, toned down to a warm brown.
    static let bar = dyn(0x84431F, 0x0B0F14)
    static let onBar = dyn(Peach.cream, 0xE6EBF2)
    /// the dashed "line" drawn across charts
    static let rule = dyn(0x5B4BC4, 0xB3A4F5)
    static let gold = dyn(0x9A6B00, 0xFFD36B)
    /// The basketball shot chart: its floor, the lines drawn on it, the numbers written on it, and the two zone colors
    /// that are neither green nor red. The slate set is the web board's dark court with its grays. In the peach set
    /// nothing is gray (the owner asked for "no gray anywhere that's not within theme", 2027-01-01): a tan floor, brown
    /// lines, the theme's ink, the soft brown where the defense is average and the tan where it has no rank. The
    /// website's peach chart is drawn in the same five colors.
    static let courtFloor = dyn(Peach.tanLight, 0x101012)
    static let courtLine = dyn(0x84431F, 0xFFFFFF, lightAlpha: 0.4, darkAlpha: 0.2)
    static let courtInk = dyn(0x3B160B, 0xFFFFFF)
    static let zoneAverage = dyn(0x7A4A35, 0x777777)
    static let zoneUnknown = dyn(Peach.tan, 0x555555)
    /// What is written on a colored cell of the Game Log. The slate set uses the ink of the palette the app shares
    /// with the website (`dark`, a near-black); the peach set uses the theme's own deep brown, so no letters are black.
    static func cellInk(dark: UInt32) -> Color { dyn(0x3B160B, dark) }
    static let star = Color(red: 0.96, green: 0.70, blue: 0.0)
    static let hiBg = Color(red: 76 / 255, green: 195 / 255, blue: 138 / 255).opacity(0.18)
    static let mdBg = Color(red: 232 / 255, green: 184 / 255, blue: 75 / 255).opacity(0.18)
    static let loBg = Color(red: 229 / 255, green: 72 / 255, blue: 77 / 255).opacity(0.15)
}

enum ThemePref: String, CaseIterable, Identifiable {
    case light, dark, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .light: return "Peach"
        case .dark: return "Dark"
        case .system: return "Match The Phone"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension View {
    /// For a screen built from the system's form (Settings, the Filters sheet): words with no color of their own
    /// take the theme's ink instead of the system's black. The peach set has no gray or black (the owner's rule,
    /// 2027-01-01). It also takes over a button drawn as plain words, so such a button inside the form is given
    /// its link color by hand; that is why this is not applied to the whole app.
    func themeInk() -> some View { foregroundStyle(Theme.text, Theme.mute, Theme.mute) }
}

struct Card: ViewModifier {
    /// the corner of every card; a band drawn across a card's top edge follows it
    static let radius: CGFloat = 16
    var padding: CGFloat = 12
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Card.radius, style: .continuous))
            // every cream shape is edged in the bar's brown
            .overlay(RoundedRectangle(cornerRadius: Card.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
            .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}

extension View {
    func card(_ padding: CGFloat = 12) -> some View { modifier(Card(padding: padding)) }

    /// A cream shape (a chip, a pill, a small panel): its fill and its brown edge. `edge` false leaves the edge off.
    func panelFill<S: InsettableShape>(_ shape: S, _ color: Color = Theme.panel, edge: Bool = true) -> some View {
        background(color, in: shape).overlay(shape.strokeBorder(Theme.edge.opacity(edge ? 1 : 0), lineWidth: Theme.edgeWidth))
    }

    /// A shape filled with the highlight (a main button, a count): the fill and the cream edge every dark shape has.
    func accentFill<S: InsettableShape>(_ shape: S) -> some View {
        background(Theme.accent, in: shape).overlay(shape.strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
    }

    /// A chip that is either chosen (the highlight, edged in cream) or not (cream, edged in brown).
    func chipFill<S: InsettableShape>(_ shape: S, on: Bool) -> some View {
        background(on ? Theme.accent : Theme.panel, in: shape)
            .overlay(shape.strokeBorder(on ? Theme.rim : Theme.edge, lineWidth: Theme.edgeWidth))
    }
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
                .foregroundStyle(v >= 70 ? Theme.link : v >= 50 ? Theme.mid : Theme.bad)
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

/// Where a logo's drawing sits inside its picture. Most logo files carry empty space around the drawing, and not the
/// same amount on every side, so a logo that is centered as a picture can still look off-center as a drawing.
struct LogoInk: Equatable {
    /// the drawing's box, in the picture's pixels
    let box: CGRect
    /// the whole picture's size, in pixels
    let full: CGSize
}

/// Small cached remote image for team and league logos. Hides itself if the logo can't be loaded.
@MainActor
final class LogoCache {
    static let shared = LogoCache()
    private let cache = NSCache<NSURL, UIImage>()
    private let cuts = NSCache<NSURL, UIImage>()
    private var inks: [URL: LogoInk] = [:]
    private var failed = Set<URL>()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]
    /// The boxes of the logos that are drawn hugged, kept between runs so a chip leaves the right room for its logo
    /// before the picture has arrived. Only those few are kept; team logos in rows and tables are not.
    private static let inkKey = "logo.ink.v1"
    private var kept: [String: [Double]] = (UserDefaults.standard.dictionary(forKey: LogoCache.inkKey) as? [String: [Double]]) ?? [:]

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    /// The drawing's box for a logo loaded this run, or kept from an earlier one.
    func ink(_ url: URL) -> LogoInk? {
        if let hit = inks[url] { return hit }
        guard let v = kept[url.absoluteString], v.count == 6, v[2] > 0, v[3] > 0, v[4] > 0, v[5] > 0 else { return nil }
        let ink = LogoInk(box: CGRect(x: v[0], y: v[1], width: v[2], height: v[3]), full: CGSize(width: v[4], height: v[5]))
        inks[url] = ink
        return ink
    }

    /// The logo cut down to its drawing, once it has loaded. (Made again from the picture if the copy was dropped.)
    func cut(_ url: URL) -> UIImage? {
        if let hit = cuts.object(forKey: url as NSURL) { return hit }
        guard let img = cache.object(forKey: url as NSURL), let cg = img.cgImage, let ink = inks[url], let part = cg.cropping(to: ink.box) else { return nil }
        let out = UIImage(cgImage: part, scale: img.scale, orientation: img.imageOrientation)
        cuts.setObject(out, forKey: url as NSURL)
        return out
    }

    /// `keepInk` is for a logo that is drawn hugged: its box is then kept for the next run.
    func load(_ url: URL, keepInk: Bool = false) async -> UIImage? {
        if let img = cache.object(forKey: url as NSURL) {
            if keepInk { keep(url) }
            return img
        }
        if failed.contains(url) { return nil }
        if let task = inflight[url] {
            let img = await task.value
            if keepInk { keep(url) }
            return img
        }
        let task = Task<UIImage?, Never> {
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { return nil }
            return img
        }
        inflight[url] = task
        let img = await task.value
        inflight[url] = nil
        if let img {
            cache.setObject(img, forKey: url as NSURL)
            measure(url, img)
            if keepInk { keep(url) }
        } else {
            failed.insert(url)
        }
        return img
    }

    private func measure(_ url: URL, _ img: UIImage) {
        guard let cg = img.cgImage, let box = LogoCache.inkBox(of: cg) else { return }
        inks[url] = LogoInk(box: box, full: CGSize(width: cg.width, height: cg.height))
        if let part = cg.cropping(to: box) {
            cuts.setObject(UIImage(cgImage: part, scale: img.scale, orientation: img.imageOrientation), forKey: url as NSURL)
        }
    }

    private func keep(_ url: URL) {
        guard let ink = inks[url] else { return }
        let v = [ink.box.minX, ink.box.minY, ink.box.width, ink.box.height, ink.full.width, ink.full.height].map { Double($0) }
        guard kept[url.absoluteString] != v else { return }
        kept[url.absoluteString] = v
        UserDefaults.standard.set(kept, forKey: LogoCache.inkKey)
    }

    /// The smallest box that holds every pixel that is not see-through; nil for a picture with nothing drawn on it.
    /// A picture with no see-through part at all gives its whole frame.
    nonisolated static func inkBox(of cg: CGImage) -> CGRect? {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return nil }
        // read at a reduced size: the box of a 500-pixel logo only has to be right to within a few pixels
        let k = min(1, 200 / Double(max(w, h)))
        let sw = max(1, Int((Double(w) * k).rounded())), sh = max(1, Int((Double(h) * k).rounded()))
        var px = [UInt8](repeating: 0, count: sw * sh * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sw, height: sh))
            return true
        }
        guard drawn else { return nil }
        var x0 = sw, y0 = sh, x1 = -1, y1 = -1
        for y in 0..<sh {
            for x in 0..<sw where px[(y * sw + x) * 4 + 3] > 20 {   // a faint halo or soft shadow is not the drawing
                if x < x0 { x0 = x }
                if x > x1 { x1 = x }
                if y < y0 { y0 = y }
                if y > y1 { y1 = y }
            }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        // back to the picture's own pixels (the rows of the read copy run top to bottom, like the picture's), a pixel generous
        let left = max(0, Int((Double(x0) / k).rounded(.down)) - 1), top = max(0, Int((Double(y0) / k).rounded(.down)) - 1)
        let right = min(w, Int((Double(x1 + 1) / k).rounded(.up)) + 1), bottom = min(h, Int((Double(y1 + 1) / k).rounded(.up)) + 1)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

struct LogoView: View {
    let url: URL?
    var size: CGFloat = 18
    /// For a logo that sits beside a label inside a chip or a pill, where the two are centered as one group. The frame
    /// is then only as wide as the drawing itself, at the size the drawing has anyway. Without this the empty space a
    /// logo file carries at its sides counts as part of the group and pushes the label off-center (the NBA mark is a
    /// tall, narrow drawing in a square picture: its chip's label sat almost 3 points to the right).
    var hug = false
    /// what is drawn: the whole picture, or for a hugged logo the picture cut down to its drawing
    @State private var image: UIImage?

    var body: some View {
        Group {
            if hug, let url, let ink = LogoCache.shared.ink(url) {
                // the same scale a square frame gives the picture, so the drawing is the size it has everywhere else
                let k = size / max(ink.full.width, ink.full.height, 1)
                // `image` is read first on purpose: the view has to be drawn again when the picture arrives
                let art = image ?? LogoCache.shared.cut(url)
                Group {
                    if let art { Image(uiImage: art).resizable() } else { Color.clear }
                }
                .frame(width: max(1, ink.box.width * k), height: max(1, ink.box.height * k))
                .frame(height: size)
            } else if let image, !hug {
                Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
            } else if url != nil {
                Color.clear.frame(width: size, height: size)
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if hug {
                image = LogoCache.shared.cut(url)   // at once when it is on hand; never another logo's picture in this one's frame
                if image == nil, await LogoCache.shared.load(url, keepInk: true) != nil { image = LogoCache.shared.cut(url) }
                return
            }
            if let hit = LogoCache.shared.cached(url) { image = hit; return }
            image = await LogoCache.shared.load(url)
        }
        .accessibilityHidden(true)
    }
}
