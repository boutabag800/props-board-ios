import SwiftUI
import ImageIO

// MARK: - Pictures in the Discord chat
// Pictures from Discord's servers can take a few seconds. SwiftUI's AsyncImage gives up on a slow one and a
// row scrolling away cancels it, so the chat uses this store instead: it owns every download, so a row that
// scrolls away or redraws never cancels one, and it keeps what arrived. See the contract, "Attachments and links".

final class ChatPictures: @unchecked Sendable {
    static let shared = ChatPictures()

    /// Longest side, in pixels, of a picture drawn in the list: it is shown inside 240 by 240 points, and the
    /// sharpest screens draw three pixels to a point.
    static let inlinePixels = 720
    /// Longest side of a picture in the full-size viewer.
    static let viewerPixels = 3000
    /// A download larger than this is refused.
    private static let maxBytes = 40 * 1024 * 1024

    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 80 * 1024 * 1024        // decoded pixels
    }

    private static func key(_ url: URL, _ pixels: Int) -> NSString { "\(pixels)|\(url.absoluteString)" as NSString }

    /// A picture already in memory, or nil.
    func cached(_ url: URL, pixels: Int) -> UIImage? { cache.object(forKey: Self.key(url, pixels)) }

    /// The picture at that address, shrunk to `pixels` on its long side, or nil when it could not be loaded.
    /// Two callers asking for the same picture share one load. `autoRetry` tries once more after 1.5 seconds
    /// before giving up; a failure is never remembered.
    func load(_ url: URL, pixels: Int, autoRetry: Bool) async -> UIImage? {
        guard let safe = Safe.webURL(url.absoluteString) else { return nil }
        let key = Self.key(safe, pixels)
        if let hit = cache.object(forKey: key) { return hit }
        let task = joinOrStart(key as String) { Task { [self] in
            var image = await attempt(safe, pixels: pixels)
            if image == nil, autoRetry {
                try? await Task.sleep(for: .milliseconds(1500))
                image = await attempt(safe, pixels: pixels)
            }
            if let image {
                cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
            }
            finish(key as String)
            return image
        } }
        return await task.value
    }

    private func joinOrStart(_ key: String, _ make: () -> Task<UIImage?, Never>) -> Task<UIImage?, Never> {
        lock.lock()
        defer { lock.unlock() }
        if let t = inflight[key] { return t }
        let t = make()
        inflight[key] = t
        return t
    }

    private func finish(_ key: String) {
        lock.lock()
        inflight[key] = nil
        lock.unlock()
    }

    private func attempt(_ url: URL, pixels: Int) async -> UIImage? {
        guard let data = await Grab.download(url, limit: Self.maxBytes) else { return nil }
        return Self.decode(data, pixels: pixels)
    }

    /// Decodes with ImageIO at the size that is shown, so a 5,000 pixel sheet never sits in memory whole.
    private static func decode(_ data: Data, pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Double) ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? Double) ?? 0
        let cg: CGImage?
        if max(w, h) > 0, max(w, h) <= Double(pixels) {
            cg = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        } else {
            cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ] as CFDictionary)
        }
        guard let cg, cg.width > 0, cg.height > 0 else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// One download that stops as soon as the answer is not a success or the body passes the size limit.
/// Downloads are kept on disk (up to 256 MB, as the servers allow), so a picture seen once is not fetched again
/// the next time the chat opens.
private final class Grab: NSObject, URLSessionDataDelegate {
    private static let config: URLSessionConfiguration = {
        let c = URLSessionConfiguration.default
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("ChatPictures", isDirectory: true)
        c.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024, directory: folder)
        c.requestCachePolicy = .useProtocolCachePolicy
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        return c
    }()

    private let limit: Int
    private var data = Data()
    private var refused = false
    private var finished = false
    private let done: (Data?) -> Void

    private init(limit: Int, done: @escaping (Data?) -> Void) {
        self.limit = limit
        self.done = done
    }

    static func download(_ url: URL, limit: Int) async -> Data? {
        await withCheckedContinuation { cont in
            let grab = Grab(limit: limit) { cont.resume(returning: $0) }
            let session = URLSession(configuration: config, delegate: grab, delegateQueue: nil)
            session.dataTask(with: URLRequest(url: url, timeoutInterval: 30)).resume()
            session.finishTasksAndInvalidate()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) || response.expectedContentLength > Int64(limit) {
            refused = true
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        data.append(chunk)
        if data.count > limit {
            refused = true
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !finished else { return }
        finished = true
        done(error == nil && !refused && !data.isEmpty ? data : nil)
    }
}

// MARK: - A picture in a row

/// A picture drawn at a set shape: a spinner while it loads, the picture, or "Tap To Retry". A tap on the
/// picture calls `onOpen`.
///
/// The chat draws every row of a page at once, so a picture decides for itself when to load: only while it
/// is within a few screens of what is showing. Far away it lets go of its pixels again (they stay in the
/// store's memory while there is room, and on disk), so a long scroll back never holds hundreds of pictures.
struct ChatPicture: View {
    let url: URL
    let aspect: CGFloat
    let label: String
    let onOpen: () -> Void
    /// The picture is drawn as large as fits a square of this side, keeping its shape.
    var box: CGFloat = 240

    @State private var image: UIImage?
    @State private var failed = false
    @State private var tries = 0
    /// Whether the picture is near what is on screen; nil until the list has said so once.
    @State private var near: Bool?
    /// The shape of the picture once it has been seen, so the row keeps its height when the pixels are let go.
    @State private var shape: CGFloat?

    private struct LoadKey: Hashable {
        let tries: Int
        let near: Bool?
    }

    init(url: URL, aspect: CGFloat, label: String, onOpen: @escaping () -> Void) {
        self.url = url
        self.aspect = aspect
        self.label = label
        self.onOpen = onOpen
        _image = State(initialValue: ChatPictures.shared.cached(url, pixels: ChatPictures.inlinePixels))
    }

    /// The size on screen, worked out from the shape instead of left to the layout: a picture that waits for
    /// its pixels and one that has them take exactly the same room, so nothing jumps when it arrives.
    private var size: CGSize {
        let a = max(0.05, shape ?? aspect)
        return a >= 1 ? CGSize(width: box, height: (box / a).rounded()) : CGSize(width: (box * a).rounded(), height: box)
    }

    var body: some View {
        Group {
            if let image {
                Button(action: onOpen) {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityHint("Opens full size.")
            } else if shape != nil, !failed {
                // seen before and let go while far away: the same shape, tappable, filled in again when near
                Button(action: onOpen) { placeholder { EmptyView() } }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityHint("Opens full size.")
            } else if failed {
                Button { failed = false; tries += 1 } label: {
                    placeholder {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                            Text("Tap To Retry").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Theme.mute)
                        .padding(6)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label) could not be loaded")
                .accessibilityHint("Tries again.")
            } else {
                placeholder { ProgressView() }
                    .accessibilityLabel("\(label), loading")
            }
        }
        .background(NearWatcher { near = $0 })
        .task(id: LoadKey(tries: tries, near: near)) {
            guard let near else { return }     // not placed yet: a picture already in memory stays as it is
            guard near else {
                if let image { shape = image.size.width / max(image.size.height, 1); self.image = nil }
                return
            }
            guard image == nil, Safe.webURL(url.absoluteString) != nil else { return }
            let loaded = await ChatPictures.shared.load(url, pixels: ChatPictures.inlinePixels, autoRetry: tries == 0)
            if Task.isCancelled { return }
            if let loaded { image = loaded; shape = loaded.size.width / max(loaded.size.height, 1) } else { failed = true }
        }
    }

    private func placeholder<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        Theme.fill
            .frame(width: size.width, height: size.height)
            .overlay { inner() }
            .contentShape(Rectangle())
    }
}

/// Tells its owner whether it sits within a few screens of what its scroll view is showing, and only when
/// that changes. Outside a scroll view it counts as near.
private struct NearWatcher: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> Probe { Probe(onChange) }
    func updateUIView(_ view: Probe, context: Context) { view.onChange = onChange }

    final class Probe: UIView {
        /// How far beyond the visible part a picture already counts as near, in points.
        private static let reach: CGFloat = 1200
        var onChange: (Bool) -> Void
        private var observers: [NSKeyValueObservation] = []
        private var last: Bool?
        private var checkedAt: CGFloat = -.greatestFiniteMagnitude

        init(_ onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observers = []
            guard window != nil else { return }
            var up = superview
            while let view = up, !(view is UIScrollView) { up = view.superview }
            guard let scroll = up as? UIScrollView else { report(true); return }
            observers = [
                // every small move of the list would be a lot of arithmetic for a page full of pictures: look again
                // only after the list has moved a good part of a screen, or when its content changed size
                scroll.observe(\.contentOffset, options: [.initial]) { [weak self] s, _ in
                    guard let self, abs(s.contentOffset.y - self.checkedAt) >= 150 else { return }
                    self.check(s)
                },
                scroll.observe(\.contentSize) { [weak self] s, _ in self?.check(s) },
            ]
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // rows above grew or shrank: this view has moved inside the list without the list scrolling
            var up = superview
            while let view = up, !(view is UIScrollView) { up = view.superview }
            if let scroll = up as? UIScrollView { check(scroll) }
        }

        private func check(_ s: UIScrollView) {
            checkedAt = s.contentOffset.y
            let mine = convert(bounds, to: s)
            let seen = s.bounds.insetBy(dx: 0, dy: -Self.reach)
            report(mine.maxY >= seen.minY && mine.minY <= seen.maxY)
        }

        private func report(_ now: Bool) {
            guard now != last else { return }
            last = now
            // never change state while SwiftUI is in the middle of a layout pass
            DispatchQueue.main.async { [weak self] in self?.onChange(now) }
        }
    }
}

// MARK: - The full-size viewer

/// A picture at full size, on black: pinch or double tap to zoom, drag to move, Close at the top right.
struct ChatImageViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failed = false
    @State private var tries = 0

    init(url: URL) {
        self.url = url
        // the list's smaller copy shows at once while the large one comes
        _image = State(initialValue: ChatPictures.shared.cached(url, pixels: ChatPictures.viewerPixels)
                       ?? ChatPictures.shared.cached(url, pixels: ChatPictures.inlinePixels))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                ZoomableImage(image: image)
                    .ignoresSafeArea()
                    .accessibilityLabel("Picture")
                    .accessibilityHint("Pinch or double tap to zoom.")
            } else if failed {
                Button { failed = false; tries += 1 } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise").font(.title2)
                        Text("Tap To Retry").font(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("The picture could not be loaded")
                .accessibilityHint("Tries again.")
            } else {
                ProgressView().tint(.white).controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.2), in: Circle())
            }
            .padding(12)
            .accessibilityLabel("Close")
        }
        .task(id: tries) {
            guard Safe.webURL(url.absoluteString) != nil else { failed = true; return }
            if tries == 0, let big = ChatPictures.shared.cached(url, pixels: ChatPictures.viewerPixels) { image = big; return }
            let loaded = await ChatPictures.shared.load(url, pixels: ChatPictures.viewerPixels, autoRetry: tries == 0)
            if Task.isCancelled { return }
            if let loaded { image = loaded } else if image == nil { failed = true }
        }
    }
}

/// A scroll view that zooms one picture: fitted and centered at first, double tap to zoom in and out.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomScroll {
        let v = ZoomScroll()
        v.show(image)
        return v
    }

    func updateUIView(_ v: ZoomScroll, context: Context) {
        if v.imageView.image !== image { v.show(image) }
    }
}

private final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()
    private var fitted = CGSize.zero          // the size the zoom limits were last worked out for

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        addSubview(imageView)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        addGestureRecognizer(double)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: UIImage) {
        // back to an unzoomed state first: a frame set on a zoomed view would be read through its transform
        minimumZoomScale = 1
        maximumZoomScale = 1
        zoomScale = 1
        imageView.image = image
        imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size
        contentOffset = .zero
        fitted = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let image = imageView.image, bounds.width > 0, bounds.height > 0 else { return }
        if fitted != bounds.size {
            // a new picture or a turned phone: fit it again
            fitted = bounds.size
            let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
            minimumZoomScale = fit
            maximumZoomScale = max(fit * 6, 1)
            zoomScale = fit
        }
        // keep a picture that is smaller than the screen in the middle
        var f = imageView.frame
        f.origin.x = contentSize.width < bounds.width ? (bounds.width - contentSize.width) / 2 : 0
        f.origin.y = contentSize.height < bounds.height ? (bounds.height - contentSize.height) / 2 : 0
        imageView.frame = f
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { setNeedsLayout() }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale * 1.05 {
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            let target = min(maximumZoomScale, max(minimumZoomScale * 3, 1))
            let p = g.location(in: imageView)
            let size = CGSize(width: bounds.width / target, height: bounds.height / target)
            zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
