import SwiftUI
import ImageIO

// MARK: - The photo on the outside cards
// The disc on a card that leads to a player card: an NHL player's own photo, the one his card shows at the top;
// every other league keeps the initials. Which photo is whose is decided in FaceBook.swift. This file reads the
// tables, loads and keeps the pictures, and draws the disc.

/// The NHL players' photo addresses, read once from the five position rank tables the first time an NHL player
/// is drawn. The Pos Rank tile reads the same tables, through the same cache.
@MainActor
final class HockeyFaces: ObservableObject {
    static let shared = HockeyFaces()

    @Published private(set) var book: FaceBook?
    /// all five tables were in: nothing more to ask for until the app is opened again
    private var whole = false
    private var loading = false
    /// when the tables were last asked for: while some are missing they are asked again, but not more than once a minute
    private var askedAt: Date?
    /// goes up on reset(), so an answer that comes back after a sign-out is dropped
    private var epoch = 0

    func reset() { book = nil; whole = false; loading = false; askedAt = nil; epoch += 1 }

    /// Called by every NHL face that is drawn.
    func need() {
        guard !whole, !loading else { return }
        if let t = askedAt, Date().timeIntervalSince(t) < 60 { return }
        loading = true
        askedAt = Date()
        let mine = epoch
        Task {
            async let c = PosRankCache.shared.table("C"), l = PosRankCache.shared.table("L"), r = PosRankCache.shared.table("R")
            async let d = PosRankCache.shared.table("D"), g = PosRankCache.shared.table("G")
            let all = await [c, l, r, d, g]
            guard mine == epoch else { return }
            loading = false
            let tables = all.compactMap { $0 }
            whole = tables.count == all.count
            let next = FaceBook(tables: tables)
            // a later try that brought fewer tables than an earlier one does not take photos away
            if next.players >= (book?.players ?? 0), next.players > 0 { book = next }
        }
    }

    /// The photo's address for a card's player, when the tables are in and have him.
    func url(player: String, team: String) -> URL? {
        guard let book, let a = book.address(player: player, club: { PosRankCache.club(team) }) else { return nil }
        return URL(string: a)
    }
}

/// The pictures themselves: loaded once, cut down to the size they are drawn at, and kept while there is room.
@MainActor
final class FaceCache {
    static let shared = FaceCache()

    private enum Got { case image(UIImage), missing, failed }

    private let cache = NSCache<NSString, UIImage>()
    /// the server said there is no such picture: not asked for again
    private var missing = Set<String>()
    /// the request itself failed: asked again after a while
    private var failedAt: [String: Date] = [:]
    private var inflight: [String: Task<Got, Never>] = [:]

    private init() { cache.totalCostLimit = 32 << 20 }

    /// The NHL's headshot is 336 pixels square. A disc of up to 36 points never shows more than 108 of them.
    private static func pixels(_ size: CGFloat) -> Int { size <= 36 ? 108 : 336 }
    private func key(_ url: URL, _ size: CGFloat) -> String { "\(FaceCache.pixels(size)) \(url.absoluteString)" }

    func cached(_ url: URL, size: CGFloat) -> UIImage? { cache.object(forKey: key(url, size) as NSString) }

    func load(_ url: URL, size: CGFloat) async -> UIImage? {
        let k = key(url, size)
        if let hit = cache.object(forKey: k as NSString) { return hit }
        if missing.contains(k) { return nil }
        if let t = failedAt[k], Date().timeIntervalSince(t) < 60 { return nil }
        let task: Task<Got, Never>
        if let running = inflight[k] {
            task = running
        } else {
            let px = FaceCache.pixels(size)
            task = Task { await FaceCache.fetch(url, px) }
            inflight[k] = task
        }
        let got = await task.value
        inflight[k] = nil
        switch got {
        case .image(let img):
            cache.setObject(img, forKey: k as NSString, cost: Int(img.size.width * img.size.height * img.scale * img.scale) * 4)
            failedAt[k] = nil
            return img
        case .missing:
            missing.insert(k)
            return nil
        case .failed:
            failedAt[k] = Date()
            return nil
        }
    }

    private nonisolated static func fetch(_ url: URL, _ maxPixel: Int) async -> Got {
        guard let (data, resp) = try? await URLSession.shared.data(from: url), let http = resp as? HTTPURLResponse else { return .failed }
        guard http.statusCode == 200 else { return (400..<500).contains(http.statusCode) ? .missing : .failed }
        guard let img = thumbnail(data, maxPixel) else { return .missing }
        return .image(img)
    }

    /// The picture decoded no larger than it is drawn: a whole headshot would hold nearly half a megabyte of memory
    /// for a 34 point disc, and the board can show hundreds of players.
    private nonisolated static func thumbnail(_ data: Data, _ maxPixel: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The disc on a card that leads to a player card.
///
/// For an NHL player it is his own photo, the one at the top of his card. The initials are what shows while the
/// photo is on its way, and what is left when there is none (a player the rank tables do not have, a picture that
/// does not load). Every other league shows the initials, as before.
struct PlayerFace: View {
    let name: String
    let sport: String
    var team: String = ""
    var size: CGFloat = 34

    var body: some View {
        if sport.uppercased() == "NHL" {
            HockeyFace(name: name, team: team, size: size)
        } else {
            PlayerBadge(name: name, size: size)
        }
    }
}

private struct HockeyFace: View {
    let name: String
    let team: String
    let size: CGFloat

    @ObservedObject private var faces = HockeyFaces.shared
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        let url = faces.url(player: name, team: team)
        // a picture already kept shows at once, with no flash of the initials when a row scrolls back in
        let image = url.flatMap { u in loaded?.url == u ? loaded?.image : FaceCache.shared.cached(u, size: size) }
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size, alignment: .top)
                    .background(Theme.chip)
                    .clipShape(Circle())
            } else {
                PlayerBadge(name: name, size: size)
            }
        }
        .frame(width: size, height: size)
        .onAppear { faces.need() }
        .task(id: url) {
            guard let url else { loaded = nil; return }
            if let hit = FaceCache.shared.cached(url, size: size) { loaded = (url, hit); return }
            let got = await FaceCache.shared.load(url, size: size)
            if Task.isCancelled { return }
            loaded = got.map { (url, $0) }
        }
        .accessibilityHidden(true)
    }
}
