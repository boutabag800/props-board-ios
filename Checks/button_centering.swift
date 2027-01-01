// Finds button-like filled shapes in a Simulator screenshot and measures how well the contents of each are centered.
// Not part of the app. Build and run it on this Mac:
//   swiftc -O -o /tmp/button_centering Checks/button_centering.swift
//   xcrun simctl io <simulator id> screenshot shot.png
//   /tmp/button_centering shot.png --eps 2 --maxh 90 [--all] [--sheet sheet.png]
// It prints one line per shape: where it is (in the Simulator tool's tap space), its size in points, and the room left
// of, right of, above and below what is drawn inside it. "OFF-X" / "OFF-Y" mark a difference of 1.5 / 2.5 points or
// more. --sheet writes a picture of the listed shapes, enlarged, with the shape's box in blue and its contents' box in
// red. Chart bars, cut-off chips at the screen's edge and anything under a fading edge are flagged wrongly: read the
// sheet before believing a flag. Pale shapes on a pale card (a tinted pill on cream) can be picked up too small.
import Foundation
import CoreGraphics
import ImageIO
import AppKit

var args = Array(CommandLine.arguments.dropFirst())
guard let path = args.first else { print("usage: measure <png> [options]"); exit(2) }
args.removeFirst()
func opt(_ name: String, _ def: Double) -> Double { if let i = args.firstIndex(of: name), i + 1 < args.count, let v = Double(args[i + 1]) { return v }; return def }
func optS(_ name: String) -> String? { if let i = args.firstIndex(of: name), i + 1 < args.count { return args[i + 1] }; return nil }
let scale = opt("--scale", 3), tap = opt("--tap", 722.0 / 440.0), tolX = opt("--tolx", 1.5), tolY = opt("--toly", 2.5)
let eps = Int(opt("--eps", 3)), epsSeed = Int(opt("--seed", 6)), showAll = args.contains("--all"), sheetPath = optS("--sheet")
let minPt = opt("--min", 18), maxWPt = opt("--maxw", 432), maxHPt = opt("--maxh", 150)

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { print("cannot read", path); exit(1) }
let w = cg.width, h = cg.height
var px = [UInt8](repeating: 0, count: w * h * 4)
px.withUnsafeMutableBytes { p in
    let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
}

// ---- regions: neighbouring pixels of nearly the same colour (a smooth gradient stays one region, an edge ends it) ----
let n = w * h
var label = [Int32](repeating: -1, count: n)
var rMinX = [Int32](), rMinY = [Int32](), rMaxX = [Int32](), rMaxY = [Int32](), rArea = [Int32]()
var stack = [Int32](); stack.reserveCapacity(1 << 16)
px.withUnsafeBufferPointer { P in
    @inline(__always) func near(_ a: Int, _ b: Int) -> Bool {
        let i = a * 4, j = b * 4
        return abs(Int(P[i]) - Int(P[j])) <= eps && abs(Int(P[i + 1]) - Int(P[j + 1])) <= eps && abs(Int(P[i + 2]) - Int(P[j + 2])) <= eps
    }
    for s in 0..<n where label[s] < 0 {
        let id = Int32(rArea.count)
        var minX = w, minY = h, maxX = 0, maxY = 0, area = 0
        label[s] = id; stack.append(Int32(s))
        // a pixel joins when it is close to its neighbour AND not far from the colour the region started with, so a pale
        // chip on a white card stays its own region even where its rounded corners fade into the card
        let s0 = Int(P[s * 4]), s1 = Int(P[s * 4 + 1]), s2 = Int(P[s * 4 + 2])
        @inline(__always) func join(_ p: Int, _ q: Int) -> Bool {
            let j = q * 4
            return near(p, q) && abs(Int(P[j]) - s0) <= epsSeed && abs(Int(P[j + 1]) - s1) <= epsSeed && abs(Int(P[j + 2]) - s2) <= epsSeed
        }
        while let p32 = stack.popLast() {
            let p = Int(p32), x = p % w, y = p / w
            area += 1
            if x < minX { minX = x }; if x > maxX { maxX = x }; if y < minY { minY = y }; if y > maxY { maxY = y }
            if x > 0, label[p - 1] < 0, join(p, p - 1) { label[p - 1] = id; stack.append(Int32(p - 1)) }
            if x < w - 1, label[p + 1] < 0, join(p, p + 1) { label[p + 1] = id; stack.append(Int32(p + 1)) }
            if y > 0, label[p - w] < 0, join(p, p - w) { label[p - w] = id; stack.append(Int32(p - w)) }
            if y < h - 1, label[p + w] < 0, join(p, p + w) { label[p + w] = id; stack.append(Int32(p + w)) }
        }
        rMinX.append(Int32(minX)); rMinY.append(Int32(minY)); rMaxX.append(Int32(maxX)); rMaxY.append(Int32(maxY)); rArea.append(Int32(area))
    }
}

func f1(_ v: Double) -> String { String(format: "%.1f", v) }

// --at x,y (tap space): say which region that pixel belongs to
if let at = optS("--at") {
    for pair in at.split(separator: ";") {
        let c = pair.split(separator: ",").compactMap { Double($0) }
        guard c.count == 2 else { continue }
        let x = min(w - 1, max(0, Int(c[0] / tap * scale))), y = min(h - 1, max(0, Int(c[1] / tap * scale)))
        let id = Int(label[y * w + x]), i = (y * w + x) * 4
        let bw = Int(rMaxX[id] - rMinX[id]) + 1, bh = Int(rMaxY[id] - rMinY[id]) + 1
        print("at tap \(Int(c[0])),\(Int(c[1])): rgb \(px[i]),\(px[i + 1]),\(px[i + 2])  region \(id)  box \(f1(Double(rMinX[id]) / scale * tap)),\(f1(Double(rMinY[id]) / scale * tap)) \(f1(Double(bw) / scale))x\(f1(Double(bh) / scale))pt  fills \(f1(100 * Double(rArea[id]) / Double(bw * bh)))%")
    }
}

struct Cand { var id: Int; var x: Int, y: Int, w: Int, h: Int; var cx0: Int, cy0: Int, cx1: Int, cy1: Int; var container = false }
var cands = [Cand]()
for id in 0..<rArea.count {
    let bw = Int(rMaxX[id] - rMinX[id]) + 1, bh = Int(rMaxY[id] - rMinY[id]) + 1
    let wp = Double(bw) / scale, hp = Double(bh) / scale
    guard wp >= minPt, hp >= minPt, wp <= maxWPt, hp <= maxHPt, Double(rArea[id]) >= 0.45 * Double(bw * bh) else { continue }
    let x0 = Int(rMinX[id]), y0 = Int(rMinY[id])
    // 0 = not this region, not yet reached; 1 = this region; 2 = reached from the frame's edge (outside the shape)
    var st = [UInt8](repeating: 0, count: bw * bh)
    for y in 0..<bh { let row = (y0 + y) * w + x0; for x in 0..<bw where label[row + x] == Int32(id) { st[y * bw + x] = 1 } }
    var q = [Int]()
    for x in 0..<bw { for y in [0, bh - 1] { let i = y * bw + x; if st[i] == 0 { st[i] = 2; q.append(i) } } }
    for y in 0..<bh { for x in [0, bw - 1] { let i = y * bw + x; if st[i] == 0 { st[i] = 2; q.append(i) } } }
    while let i = q.popLast() {
        let x = i % bw, y = i / bw
        if x > 0, st[i - 1] == 0 { st[i - 1] = 2; q.append(i - 1) }
        if x < bw - 1, st[i + 1] == 0 { st[i + 1] = 2; q.append(i + 1) }
        if y > 0, st[i - bw] == 0 { st[i - bw] = 2; q.append(i - bw) }
        if y < bh - 1, st[i + bw] == 0 { st[i + bw] = 2; q.append(i + bw) }
    }
    var cx0 = bw, cy0 = bh, cx1 = -1, cy1 = -1, cnt = 0
    for y in 0..<bh { for x in 0..<bw where st[y * bw + x] == 0 { cnt += 1; if x < cx0 { cx0 = x }; if x > cx1 { cx1 = x }; if y < cy0 { cy0 = y }; if y > cy1 { cy1 = y } } }
    guard cnt >= 24 else { continue }   // nothing inside: a plain filled shape, not a button with contents
    cands.append(Cand(id: id, x: x0, y: y0, w: bw, h: bh, cx0: cx0, cy0: cy0, cx1: cx1, cy1: cy1))
}
// a shape that holds another shape with contents of its own is a holder (a track with its selected pill, a card with chips)
for i in cands.indices {
    let a = cands[i]
    for (j, b) in cands.enumerated() where j != i {
        if b.x > a.x, b.y > a.y, b.x + b.w < a.x + a.w, b.y + b.h < a.y + a.h { cands[i].container = true; break }
    }
}
cands.sort { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }

var shown = [(Cand, String)]()
var flagged = 0, plain = 0, holders = 0
for c in cands {
    let L = Double(c.cx0) / scale, R = Double(c.w - 1 - c.cx1) / scale, T = Double(c.cy0) / scale, B = Double(c.h - 1 - c.cy1) / scale
    let offX = abs(L - R) >= tolX, offY = abs(T - B) >= tolY
    if c.container { holders += 1 } else if offX || offY { flagged += 1 } else { plain += 1 }
    let tx = Int((Double(c.x) / scale * tap).rounded()), ty = Int((Double(c.y) / scale * tap).rounded())
    let tw = Int((Double(c.w) / scale * tap).rounded()), th = Int((Double(c.h) / scale * tap).rounded())
    let tag = c.container ? "holder" : (offX && offY ? "OFF-X OFF-Y" : offX ? "OFF-X" : offY ? "OFF-Y" : "ok")
    let line = "tap \(tx),\(ty),\(tw),\(th)  \(f1(Double(c.w) / scale))x\(f1(Double(c.h) / scale))pt  L \(f1(L)) R \(f1(R))  T \(f1(T)) B \(f1(B))  \(tag)"
    if showAll || ((offX || offY) && (!c.container || Double(c.w) / scale < 200)) { shown.append((c, line)) }   // a small holder (a tile with a ring in it) is still a button
}
print("\(w)x\(h)px, \(cands.count) shapes with contents: \(flagged) off-center, \(plain) centered, \(holders) holders")
for (i, s) in shown.enumerated() { print("#\(i + 1)  \(s.1)") }

// ---- a sheet of the shown shapes, enlarged, with the shape's box in blue and its contents' box in red ----
if let sheetPath, !shown.isEmpty {
    let pad = Int(8 * scale), gap = 14, labelH = 30, maxW = 1500
    var tiles = [(c: Cand, sx: Int, sy: Int, sw: Int, sh: Int, dx: Int, dy: Int)]()
    var x = gap, y = gap, rowH = 0
    for (c, _) in shown {
        let sx = max(0, c.x - pad), sy = max(0, c.y - pad), ex = min(w, c.x + c.w + pad), ey = min(h, c.y + c.h + pad)
        let sw = ex - sx, sh = ey - sy
        if x + sw + gap > maxW, x > gap { x = gap; y += rowH + gap; rowH = 0 }
        tiles.append((c, sx, sy, sw, sh, x, y + labelH)); x += max(sw, 150) + gap; rowH = max(rowH, sh + labelH)
    }
    let sheetW = maxW, sheetH = y + rowH + gap
    let ctx = CGContext(data: nil, width: sheetW, height: sheetH, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))
    let ns = NSGraphicsContext(cgContext: ctx, flipped: false); NSGraphicsContext.current = ns
    for (i, t) in tiles.enumerated() {
        if let crop = cg.cropping(to: CGRect(x: t.sx, y: t.sy, width: t.sw, height: t.sh)) {
            ctx.draw(crop, in: CGRect(x: t.dx, y: sheetH - t.dy - t.sh, width: t.sw, height: t.sh))
        }
        func box(_ bx: Int, _ by: Int, _ bw: Int, _ bh: Int, _ col: CGColor) {
            ctx.setStrokeColor(col); ctx.setLineWidth(1)
            ctx.stroke(CGRect(x: Double(t.dx + bx - t.sx) + 0.5, y: Double(sheetH - t.dy - (by - t.sy) - bh) + 0.5, width: Double(bw - 1), height: Double(bh - 1)))
        }
        box(t.c.x, t.c.y, t.c.w, t.c.h, CGColor(red: 0.1, green: 0.4, blue: 1, alpha: 1))
        box(t.c.x + t.c.cx0, t.c.y + t.c.cy0, t.c.cx1 - t.c.cx0 + 1, t.c.cy1 - t.c.cy0 + 1, CGColor(red: 1, green: 0.1, blue: 0.1, alpha: 1))
        let s = NSAttributedString(string: "#\(i + 1)", attributes: [.font: NSFont.boldSystemFont(ofSize: 20), .foregroundColor: NSColor.white])
        s.draw(at: CGPoint(x: t.dx, y: sheetH - t.dy + 4))
    }
    if let out = ctx.makeImage(), let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: sheetPath) as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(dst, out, nil); CGImageDestinationFinalize(dst); print("sheet: \(sheetPath) \(sheetW)x\(sheetH)")
    }
}
