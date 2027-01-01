// Makes the PropsBag title picture on the Props tab (Assets.xcassets/PropsBagWordmark): lettering cut out of one of the
// owner's logo pictures and filled with the bottom bar's brown leather.
//   swiftc -O -parse-as-library Checks/title_wordmark.swift -o /tmp/title_wordmark
// THE APP'S PICTURE NOW (2026-12-31): the black script "PropsBag" of the flat logo (yellow shield on red), no border:
//   /tmp/title_wordmark Checks/art/flat-logo.webp PropsBag/Assets.xcassets/LeatherGrain.imageset/leather-grain@2x.png <outdir> 70 0 0 0 240,630,570,215 2 dark real
// (Checks/art/ holds the three logo pictures as the owner sent them; it is not in the repository.)
// The words after the output folder, each optional:
//   1. the picture's height on screen, in points (62)
//   2. how wide a cream trim is, in points; 0 draws whole leather lettering with no trim (0)
//   3. how much is shaved off the lettering's outer edge, in points (2.0 without a trim, 1.3 with: the stitched logos'
//      gold stitching; the flat logo's ink has a true edge and takes 0)
//   4. how dark a seam is pressed where two letters meet, whole lettering only (0; it reads as a crack, so unused)
//   5. where the lettering is in the picture, as x,y,width,height (the script on the stitched shield badge)
//   6. how wide the blur that smooths the lettering's edge is, in work pixels (4; the flat logo takes 2)
//   7. "dark" when the lettering is dark ink on a light ground (the flat logo); otherwise it is cream and gold on the bag
//   8. "real" for real leather (whole lettering only): the same shape, drawn as a piece cut from a pebbled hide and lit
//      from the upper left. The pebbles are irregular cells with soft dark creases between them, made here and not
//      taken from the grain tile; there are pores, faint wrinkles, a wandering tone, a satin sheen, a burnished edge
//      and a tight shadow. Its average color stays the bar's. The picture grows by the shadow's room, so the height
//      is 70 where the flat picture's was 64, for letters of the same size.
// How the title got here, all at the owner's word on 2026-12-31: the stitched shield badge's script in leather with a
// cream trim, then a thin trim, then no border (the page showed between letters), then "all whole and complete, has no
// gaps" (that script's letters overlap, so without their stitched outlines they ran together), then the first logo's
// block letters (PROPS over BAG: 80 0 1.5 0 250,584,520,282 5 on Checks/art/first-logo.webp), and then the flat logo's
// black script, which is drawn as one clean shape and needed no repair.
// It writes wordmark.png, wordmark@2x.png and wordmark@3x.png (and the large working picture) into <outdir>.
import Foundation
import CoreGraphics
import ImageIO

func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float { let t = min(max((x - e0) / (e1 - e0), 0), 1); return t * t * (3 - 2 * t) }

func boxBlur(_ a: inout [Float], _ w: Int, _ h: Int, _ r: Int) {
    guard r > 0 else { return }
    var t = [Float](repeating: 0, count: w * h)
    let n = Float(2 * r + 1)
    for y in 0..<h {
        var s: Float = 0
        for x in -r...r { s += a[y * w + min(max(x, 0), w - 1)] }
        for x in 0..<w { t[y * w + x] = s / n; s += a[y * w + min(x + r + 1, w - 1)] - a[y * w + max(x - r, 0)] }
    }
    for x in 0..<w {
        var s: Float = 0
        for y in -r...r { s += t[min(max(y, 0), h - 1) * w + x] }
        for y in 0..<h { a[y * w + x] = s / n; s += t[min(y + r + 1, h - 1) * w + x] - t[max(y - r, 0) * w + x] }
    }
}

func load(_ path: String) -> (px: [UInt8], w: Int, h: Int, img: CGImage)? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let w = img.width, h = img.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (px, w, h, img)
}

func save(_ px: [UInt8], _ w: Int, _ h: Int, _ path: String) {
    var buf = px
    let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, ctx.makeImage()!, nil); CGImageDestinationFinalize(dst)
}

@main struct Wordmark {
    static func main() {
        let a = CommandLine.arguments
        guard a.count >= 4, let badge = load(a[1]), let grain = load(a[2]) else { print("usage: wordmark <badge> <grain> <outdir> [points]"); return }
        let points = a.count > 4 ? (Double(a[4]) ?? 62) : 62
        let k = 4                                   // work at four times the picture's size
        // The lettering's place in the picture, with room around it. With nothing said it is the script on the shield
        // badge (the 1024 picture); an eighth argument "x,y,width,height" names another place, which is how the block
        // letters of the first logo (PROPS over BAG on the red bag) are cut: 250,584,520,282 in that 1024 picture.
        var region = CGRect(x: 322, y: 498, width: 372, height: 164)
        if a.count > 8 {
            let n = a[8].split(separator: ",").compactMap { Double($0) }
            if n.count == 4 { region = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) }
        }
        let crop = badge.img.cropping(to: region)!
        let w = crop.width * k, h = crop.height * k
        var big = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &big, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))

        // 1. which pixels are lettering. On the two stitched logos the letters are cream edged in gold on an orange bag:
        // both are far greener than the bag. On the flat logo (black script on a yellow shield, red around it) a tenth
        // argument "dark" says the lettering is the dark ink: black is dark in every channel, yellow and red are not.
        let darkInk = a.count > 10 && a[10] == "dark"
        var m = [Float](repeating: 0, count: w * h)
        if darkInk {
            for i in 0..<(w * h) { m[i] = smooth(150 / 255, 60 / 255, Float(max(big[i * 4], big[i * 4 + 1], big[i * 4 + 2])) / 255) }
        } else {
            // (green over red, so a shaded fold of the bag or of a letter does not move the line: bag up to 0.55, gold from 0.8)
            for i in 0..<(w * h) { let r = max(Float(big[i * 4]), 1); m[i] = Float(big[i * 4]) < 90 ? 0 : smooth(0.62, 0.74, Float(big[i * 4 + 1]) / r) }
        }
        // the gold edge is stitched, so it is frayed: a blur and a cut make one clean outline of it. A ninth argument
        // sets how wide the blur is, in work pixels (4; the first logo's stitches are coarser and take 9)
        let soften = a.count > 9 ? (Int(a[9]) ?? 4) : 4
        for _ in 0..<3 { boxBlur(&m, w, h, soften) }
        for i in 0..<(w * h) { m[i] = smooth(0.42, 0.58, m[i]) }

        // 2. keep the letters and the tail, drop anything small or cut by the region's edge
        var label = [Int32](repeating: 0, count: w * h), next: Int32 = 0, keep = Set<Int32>(), stack: [Int] = []
        for start in 0..<(w * h) where m[start] > 0.5 && label[start] == 0 {
            next += 1; label[start] = next; stack = [start]
            var area = 0, edge = false
            while let p = stack.popLast() {
                area += 1
                let x = p % w, y = p / w
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 { edge = true }
                for q in [x > 0 ? p - 1 : -1, x < w - 1 ? p + 1 : -1, y > 0 ? p - w : -1, y < h - 1 ? p + w : -1] where q >= 0 && m[q] > 0.5 && label[q] == 0 { label[q] = next; stack.append(q) }
            }
            if area >= 1200 && !edge { keep.insert(next) }
            print("piece \(next): \(area) px\(edge ? ", cut by the edge" : "")\(area >= 1200 && !edge ? "" : "  (dropped)")")
        }
        var inside = [Bool](repeating: false, count: w * h)
        for i in 0..<(w * h) {
            // a soft pixel beside a kept piece stays soft; a pixel of a dropped piece goes
            if m[i] > 0.5 { inside[i] = keep.contains(label[i]); if !inside[i] { m[i] = 0 } }
        }
        // soft edge pixels (0 < m <= 0.5) that touch no kept piece are cleared
        var near = inside
        for _ in 0..<3 { var n2 = near; for y in 1..<(h - 1) { for x in 1..<(w - 1) { let p = y * w + x; if !near[p] && (near[p - 1] || near[p + 1] || near[p - w] || near[p + w]) { n2[p] = true } } }; near = n2 }
        for i in 0..<(w * h) where !near[i] { m[i] = 0 }

        // 2b. the letters themselves are the cream insides; the gold edge between and around them becomes the trim.
        // Cream is far bluer than gold (about 180 against 105).
        var f = [Float](repeating: 0, count: w * h)
        // (blue over red: gold up to 0.54, cream from 0.67, whatever the light on it)
        for i in 0..<(w * h) { let r = max(Float(big[i * 4]), 1); f[i] = smooth(0.56, 0.65, Float(big[i * 4 + 2]) / r) }
        for _ in 0..<3 { boxBlur(&f, w, h, 3) }
        for i in 0..<(w * h) { f[i] = inside[i] ? smooth(0.42, 0.58, f[i]) : 0 }
        var flabel = [Int32](repeating: 0, count: w * h), fnext: Int32 = 0, fdrop = Set<Int32>()
        for start in 0..<(w * h) where f[start] > 0.5 && flabel[start] == 0 {
            fnext += 1; flabel[start] = fnext; stack = [start]
            var area = 0
            while let p = stack.popLast() {
                area += 1
                let x = p % w, y = p / w
                for q in [x > 0 ? p - 1 : -1, x < w - 1 ? p + 1 : -1, y > 0 ? p - w : -1, y < h - 1 ? p + w : -1] where q >= 0 && f[q] > 0.5 && flabel[q] == 0 { flabel[q] = fnext; stack.append(q) }
            }
            if area < 500 { fdrop.insert(fnext) }
            print("letter piece \(fnext): \(area) px\(area < 500 ? "  (dropped)" : "")")
        }
        for i in 0..<(w * h) where f[i] > 0.5 && fdrop.contains(flabel[i]) { f[i] = 0 }
        let core = f.map { $0 > 0.5 }
        // soft pixels that touch no letter are cleared, so no faint line is left where a speck was dropped
        var fnear = core
        for _ in 0..<3 { var n2 = fnear; for y in 1..<(h - 1) { for x in 1..<(w - 1) { let p = y * w + x; if !fnear[p] && (fnear[p - 1] || fnear[p + 1] || fnear[p - w] || fnear[p + w]) { n2[p] = true } } }; fnear = n2 }
        for i in 0..<(w * h) where !fnear[i] { f[i] = 0 }

        // 3. distances (chamfer, three units to a pixel)
        let far: Int32 = 1 << 28
        func chamfer(_ d: inout [Int32]) {
            for y in 1..<(h - 1) { for x in 1..<(w - 1) { let p = y * w + x; if d[p] > 0 { d[p] = min(d[p], d[p - 1] + 3, d[p - w] + 3, d[p - w - 1] + 4, d[p - w + 1] + 4) } } }
            for y in stride(from: h - 2, through: 1, by: -1) { for x in stride(from: w - 2, through: 1, by: -1) { let p = y * w + x; if d[p] > 0 { d[p] = min(d[p], d[p + 1] + 3, d[p + w] + 3, d[p + w + 1] + 4, d[p + w - 1] + 4) } } }
        }
        // how deep inside the whole lettering each pixel is
        var dAll = [Int32](repeating: 0, count: w * h)
        for i in 0..<(w * h) { dAll[i] = inside[i] ? far : 0 }
        chamfer(&dAll)
        // which letter each pixel is nearest to (the letters' numbers spread outward from their cream insides)
        var dCore = [Int32](repeating: far, count: w * h), who = [Int32](repeating: 0, count: w * h)
        for i in 0..<(w * h) where core[i] { dCore[i] = 0; who[i] = flabel[i] }
        func pull(_ p: Int, _ q: Int, _ cost: Int32) { if dCore[q] + cost < dCore[p] { dCore[p] = dCore[q] + cost; who[p] = who[q] } }
        for y in 1..<(h - 1) { for x in 1..<(w - 1) { let p = y * w + x; pull(p, p - 1, 3); pull(p, p - w, 3); pull(p, p - w - 1, 4); pull(p, p - w + 1, 4) } }
        for y in stride(from: h - 2, through: 1, by: -1) { for x in stride(from: w - 2, through: 1, by: -1) { let p = y * w + x; pull(p, p + 1, 3); pull(p, p + w, 3); pull(p, p + w + 1, 4); pull(p, p + w - 1, 4) } }
        // the lines between letters: where the nearest letter changes. Without them the script runs together.
        var dSep = [Int32](repeating: far, count: w * h)
        for y in 1..<(h - 1) { for x in 1..<(w - 1) {
            let p = y * w + x
            guard inside[p], who[p] != 0 else { continue }
            if (inside[p + 1] && who[p + 1] != 0 && who[p + 1] != who[p]) || (inside[p + w] && who[p + w] != 0 && who[p + w] != who[p]) { dSep[p] = 0 }
        } }
        chamfer(&dSep)

        // 4. how the lettering is drawn, and the box it fills.
        // Whole (trim 0, the way the app's picture is made now): the lettering is one piece of leather. Its outer edge is
        // the badge lettering's own edge with most of the gold stitching shaved off, and the places where two letters'
        // stitching met are leather too, so the script joins up and nothing shows between the letters. The owner had a
        // cream trim first, then none, with the page showing where the stitching had been, and then asked for the wording
        // "all whole and complete, has no gaps" (2026-12-31). Only the letters' own holes (o, p, a, g, B, P) stay open.
        // With a trim: the same piece of leather with a cream band along its outer edge and a cream line between letters.
        let trimPoints = a.count > 5 ? (Double(a[5]) ?? 0) : 0
        let whole = trimPoints <= 0
        // the stitching is about 2.2 points wide: shaving 2.0 brings the leather's outer edge to the letters' own cream
        // edge, which keeps their holes and the notches between them open (1.6 was tried: fuller, but harder to read);
        // with a trim, 1.3 leaves room for the trim outside the same edge
        let shavePoints = a.count > 6 ? (Double(a[6]) ?? (whole ? 2.0 : 1.3)) : (whole ? 2.0 : 1.3)
        var x0 = w, x1 = 0, y0 = h, y1 = 0
        for y in 0..<h { for x in 0..<w where m[y * w + x] > 0.02 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        // "real" among the words: leather with depth (see step 5), which needs room around the lettering for its shadow
        let real = a.contains("real")
        let pad = real ? 44 : 6
        x0 = max(x0 - pad, 0); y0 = max(y0 - pad, 0); x1 = min(x1 + pad, w - 1); y1 = min(y1 + pad, h - 1)
        var bw = x1 - x0 + 1, bh = y1 - y0 + 1
        var perPoint = Double(bh) / points                        // work pixels for one point on screen
        let trim = Float(trimPoints * perPoint), shave = Float(shavePoints * perPoint)
        // a third optional number, for the whole lettering only: how dark the seam between two letters is pressed
        // (0 for none; 0.5 is half as bright)
        let seam = Float(a.count > 7 ? (Double(a[7]) ?? 0) : 0)

        /// At one work pixel: how solid the lettering is, how much of it is leather (the rest is cream), and how far
        /// inside the leather's own edge the pixel is.
        func look(_ p: Int) -> (alpha: Float, fill: Float, edge: Float) {
            guard inside[p] else { return (0, 0, 0) }
            let depth = Float(dAll[p]) / 3 - shave               // how far inside the lettering's (shaved) outer edge
            let alpha = smooth(-0.9, 0.9, depth)
            let sep = Float(dSep[p]) / 3                          // how far from a line between two letters
            // whole: all leather. Where two letters meet the leather is pressed a little darker (a seam, not a gap), when
            // a seam is asked for, so the script still reads letter by letter.
            if whole { return (alpha, 1, depth) }
            // leather everywhere but the trim: a band along the outer edge, and half a band each side of a line between letters
            let fill = smooth(trim - 0.9, trim + 0.9, depth) * smooth(trim / 2 - 0.9, trim / 2 + 0.9, sep)
            return (alpha, fill, min(depth - trim, sep - trim / 2))
        }
        if whole {
            // without the stitching the lettering is smaller than its first box: the picture is cut to the leather
            x0 = w; x1 = 0; y0 = h; y1 = 0
            for y in 0..<h { for x in 0..<w where look(y * w + x).alpha > 0.02 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
            x0 = max(x0 - pad, 0); y0 = max(y0 - pad, 0); x1 = min(x1 + pad, w - 1); y1 = min(y1 + pad, h - 1)
            bw = x1 - x0 + 1; bh = y1 - y0 + 1
            perPoint = Double(bh) / points
        }
        // how many separate pieces the leather is in: the lettering itself, and nothing else, is what "whole" means
        var seen = [Bool](repeating: false, count: w * h), pieces: [Int] = []
        for start in 0..<(w * h) where !seen[start] && look(start).alpha > 0.5 {
            seen[start] = true; stack = [start]
            var area = 0
            while let q = stack.popLast() {
                area += 1
                let x = q % w, y = q / w
                for n in [x > 0 ? q - 1 : -1, x < w - 1 ? q + 1 : -1, y > 0 ? q - w : -1, y < h - 1 ? q + w : -1] where n >= 0 && !seen[n] && look(n).alpha > 0.5 { seen[n] = true; stack.append(n) }
            }
            pieces.append(area)
        }
        print("letters: \(bw) x \(bh) at \(k)x of the picture (\(Double(bw) / Double(bh)) wide for 1 tall)")
        print(whole ? String(format: "whole leather lettering, %.2f points shaved off the outer edge", shavePoints)
                    : String(format: "trim %.2f points (%.1f work pixels), %.2f points shaved off the outer edge", trimPoints, trim, shavePoints))
        print("separate pieces of lettering: \(pieces.count) (sizes in work pixels: \(pieces.sorted(by: >)))")

        // 5. color: the bar's brown under its leather grain, and the cards' cream where there is a trim
        let bar: (Float, Float, Float) = (0x84 / 255, 0x43 / 255, 0x1F / 255), cream: (Float, Float, Float) = (0xF6 / 255, 0xEB / 255, 0xD2 / 255)
        // the bar draws its 176-pixel grain tile across 88 points
        let tilePerWork = Double(grain.w) / (88.0 * perPoint)
        func grainAt(_ x: Int, _ y: Int) -> Float {
            let u = Double(x) * tilePerWork, v = Double(y) * tilePerWork
            let ux = Int(u) % grain.w, vy = Int(v) % grain.h
            return Float(grain.px[(vy * grain.w + ux) * 4]) / 255
        }
        func overlay(_ b: Float, _ g: Float) -> Float { let o = b < 0.5 ? 2 * b * g : 1 - 2 * (1 - b) * (1 - g); return b + 0.7 * (o - b) }
        var out = [UInt8](repeating: 0, count: bw * bh * 4)
        if real && whole {
            // REAL LEATHER. The lettering keeps its exact shape (the same edge as the flat rendering) and is drawn as a
            // piece cut from a pebbled hide, lit from the upper left. What makes a hide read as a hide, and what is
            // built here: pebbles that are irregular cells of different sizes with dark creases between them (the way the
            // leather of the owner's shield badge looks up close), each pebble a slightly different tone; pores; a few
            // long faint wrinkles; a tone that wanders; a satin sheen, not a plastic shine; a cut edge that is only just
            // rounded and burnished darker; and a tight contact shadow on the page. The owner: "make the leather with
            // realism", then "Retaining the shape, can you make the leather look more realistic?" (2026-12-31).
            let pp = Float(perPoint)
            func rnd(_ x: Int, _ y: Int, _ k: Int) -> Float {
                var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ k &* 2246822519)
                n = (n ^ (n >> 13)) &* 1274126177
                return Float((n ^ (n >> 16)) & 0xFFFF) / 65536
            }
            func wander(_ u: Float, _ v: Float, _ k: Int) -> Float {
                let x0 = Int(u.rounded(.down)), y0 = Int(v.rounded(.down))
                let fx = smooth(0, 1, u - Float(x0)), fy = smooth(0, 1, v - Float(y0))
                return (rnd(x0, y0, k) * (1 - fx) + rnd(x0 + 1, y0, k) * fx) * (1 - fy) + (rnd(x0, y0 + 1, k) * (1 - fx) + rnd(x0 + 1, y0 + 1, k) * fx) * fy
            }
            // the pebbles: one point in most squares of a grid, moved about inside its square; a pixel belongs to the point
            // nearest it. A square left empty makes the pebbles around it larger, so sizes vary as they do on a hide.
            let pitchPoints: Float = 1.3                               // the grid's pitch, in points on screen
            let pitch = pitchPoints * pp
            func pebble(_ x: Float, _ y: Float) -> (top: Float, tone: Float, lift: Float) {
                let gx = x / pitch, gy = y / pitch, cx = Int(gx.rounded(.down)), cy = Int(gy.rounded(.down))
                var f1 = Float.greatestFiniteMagnitude, f2 = Float.greatestFiniteMagnitude, ix = 0, iy = 0
                for dy in -2...2 { for dx in -2...2 {
                    let qx = cx + dx, qy = cy + dy
                    if rnd(qx, qy, 7) < 0.24 { continue }               // an empty square
                    let px = Float(qx) + 0.12 + 0.76 * rnd(qx, qy, 1), py = Float(qy) + 0.12 + 0.76 * rnd(qx, qy, 2)
                    let d = ((px - gx) * (px - gx) + (py - gy) * (py - gy)).squareRoot()
                    if d < f1 { f2 = f1; f1 = d; ix = qx; iy = qy } else if d < f2 { f2 = d }
                } }
                // how far from the crease between this pebble and the next, in points; the crease is narrow, the top flat,
                // with a slight dome
                let edge = (f2 - f1) * pitchPoints
                let rise = smooth(0.0, 0.52, edge)                      // a soft shoulder: a hide's creases are not cut lines
                let dome = 1 - min(f1 * pitchPoints / 1.3, 1) * min(f1 * pitchPoints / 1.3, 1)
                return (rise * (0.74 + 0.26 * dome), 0.92 + 0.16 * rnd(ix, iy, 3), 0.82 + 0.36 * rnd(ix, iy, 4))
            }
            var solid = [Float](repeating: 0, count: bw * bh), deep = [Float](repeating: 0, count: bw * bh), high = [Float](repeating: 0, count: bw * bh)
            var crease = [Float](repeating: 1, count: bw * bh), tone = [Float](repeating: 1, count: bw * bh)
            let roundOver: Float = 0.95, thick: Float = 0.5, relief: Float = 0.25
            for y in 0..<bh { for x in 0..<bw {
                let l = look((y + y0) * w + (x + x0)), i = y * bw + x
                solid[i] = l.alpha
                guard l.alpha > 0 else { continue }
                deep[i] = max(l.edge, 0) / pp
                let fx = Float(x), fy = Float(y)
                let pb = pebble(fx, fy)
                // a wrinkle: a long thin line where a slow noise crosses its middle, here and there
                let fold = (1 - smooth(0, 0.03, abs(wander(fx / (12 * pp), fy / (12 * pp), 11) - 0.5))) * smooth(0.45, 0.7, wander(fx / (20 * pp) + 9, fy / (20 * pp) + 9, 12))
                // pores: the finest grain, a pixel or two of the finished picture
                let pore = rnd(x / 3, y / 3, 13)
                let t = min(deep[i] / roundOver, 1)
                high[i] = thick * (1 - (1 - t) * (1 - t)) + relief * pb.top * pb.lift - 0.06 * fold + 0.012 * (pore - 0.5)
                crease[i] = pb.top
                tone[i] = pb.tone * (1 - 0.16 * fold) * (1 + 0.07 * (pore - 0.5))
            } }
            boxBlur(&high, bw, bh, 1)                               // takes the steps out of the distances
            // the shadow on the page: a tight dark one right under the edge and a wider, fainter one
            func cast(_ dxp: Float, _ dyp: Float, _ blurp: Float) -> [Float] {
                var sh = [Float](repeating: 0, count: bw * bh)
                let sx = Int((dxp * pp).rounded()), sy = Int((dyp * pp).rounded())
                for y in sy..<bh { for x in sx..<bw { sh[y * bw + x] = solid[(y - sy) * bw + (x - sx)] } }
                for _ in 0..<3 { boxBlur(&sh, bw, bh, max(Int((blurp * pp).rounded()), 1)) }
                return sh
            }
            let near = cast(0.3, 0.55, 0.22), far = cast(0.6, 1.3, 0.7)
            // the light: from the upper left, toward the viewer
            func unit(_ v: (Float, Float, Float)) -> (Float, Float, Float) { let n = (v.0 * v.0 + v.1 * v.1 + v.2 * v.2).squareRoot(); return (v.0 / n, v.1 / n, v.2 / n) }
            let light = unit((-0.40, -0.60, 0.69)), half = unit((light.0, light.1, light.2 + 1))
            let flatSatin = Float(pow(Double(half.2), 9)), flatGlint = Float(pow(Double(half.2), 46))
            let shade: (Float, Float, Float) = (0x2E / 255, 0x12 / 255, 0x08 / 255)      // the shadow's brown
            for y in 1..<(bh - 1) { for x in 1..<(bw - 1) {
                let i = y * bw + x, aL = solid[i], aS = min(near[i] * 0.30 + far[i] * 0.20, 1) * (1 - aL)
                guard aL > 0 || aS > 0.004 else { continue }
                var r: Float = 0, g: Float = 0, b: Float = 0
                if aL > 0 {
                    // which way the surface faces: from how its height changes to either side
                    let n = unit((-(high[i + 1] - high[i - 1]) * pp / 2, -(high[i + bw] - high[i - bw]) * pp / 2, 1))
                    let facing = max(n.0 * light.0 + n.1 * light.1 + n.2 * light.2, 0)
                    var lit = min(0.40 + 0.60 * facing / light.2, 1.32)                   // 1 where the leather lies flat
                    lit *= 1 - 0.12 * (1 - crease[i]) * (1 - crease[i])                   // less light reaches into a crease
                    lit *= 1.05 - 0.10 * (Float(x) / Float(bw) * 0.45 + Float(y) / Float(bh) * 0.55)   // the light falls off across the piece
                    let nh = max(n.0 * half.0 + n.1 * half.1 + n.2 * half.2, 0)
                    // a satin sheen over the whole surface and a small glint on the shoulders of the pebbles
                    let satin = max(Float(pow(Double(nh), 9)) - flatSatin * 0.55, 0) * 0.11
                    let glint = max(Float(pow(Double(nh), 46)) - flatGlint, 0) * 0.24 * crease[i]
                    // the hide's own color: dye sits darker in the creases, the tone wanders, the cut edge is burnished
                    let dye = 1 - 0.20 * (1 - crease[i]) * (1 - crease[i])
                    let drift = 1 + 0.12 * (wander(Float(x) / (10 * pp), Float(y) / (10 * pp), 21) - 0.5) + 0.07 * (wander(Float(x) / (4 * pp) + 40, Float(y) / (4 * pp) + 40, 22) - 0.5)
                    let burnish = 1 - 0.30 * (1 - smooth(0, 0.75, deep[i]))
                    // (1.13 brings the piece's average back to the bar's own brown after the creases and the edge darken it)
                    let k = 1.13 * lit * tone[i] * dye * drift * burnish
                    // shaded leather turns redder and deeper, lit leather warmer
                    let warm = min(max(k - 0.6, 0) / 0.8, 1)
                    let sheen = satin + glint
                    r = min(bar.0 * k * (1.02 + 0.02 * warm) + sheen, 1)
                    g = min(bar.1 * k * (0.93 + 0.10 * warm) + sheen * 0.86, 1)
                    b = min(bar.2 * k * (0.86 + 0.16 * warm) + sheen * 0.68, 1)
                }
                let alpha = aL + aS, o = i * 4
                out[o] = UInt8(min(max(r * aL + shade.0 * aS, 0), 1) * 255)
                out[o + 1] = UInt8(min(max(g * aL + shade.1 * aS, 0), 1) * 255)
                out[o + 2] = UInt8(min(max(b * aL + shade.2 * aS, 0), 1) * 255)
                out[o + 3] = UInt8(min(alpha, 1) * 255)
            } }
        } else {
            for y in 0..<bh { for x in 0..<bw {
                let l = look((y + y0) * w + (x + x0))
                guard l.alpha > 0 else { continue }
                let alpha = l.alpha, fill = l.fill
                let g = grainAt(x, y)
                // a little shade just inside the leather's edge, so the edge is crisp against the cream or the page
                var shade = 1 - (whole ? 0.2 : 0.14) * (1 - smooth(0, Float(1.2 * perPoint), l.edge))
                // the seam, when one is asked for: a narrow darker line of the same leather where two letters meet
                if whole, seam > 0 { shade *= 1 - seam * (1 - smooth(Float(0.15 * perPoint), Float(0.6 * perPoint), Float(dSep[(y + y0) * w + (x + x0)]) / 3)) }
                let lr = overlay(bar.0, g) * shade, lg = overlay(bar.1, g) * shade, lb = overlay(bar.2, g) * shade
                let r = cream.0 + (lr - cream.0) * fill, gg = cream.1 + (lg - cream.1) * fill, b = cream.2 + (lb - cream.2) * fill
                let o = (y * bw + x) * 4
                out[o] = UInt8(min(max(r * alpha, 0), 1) * 255); out[o + 1] = UInt8(min(max(gg * alpha, 0), 1) * 255); out[o + 2] = UInt8(min(max(b * alpha, 0), 1) * 255); out[o + 3] = UInt8(alpha * 255)
            } }
        }
        save(out, bw, bh, a[3] + "/wordmark-work.png")

        // 6. the three sizes
        var buf = out
        let srcCtx = CGContext(data: &buf, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: bw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let picture = srcCtx.makeImage()!
        for (name, scale) in [("wordmark.png", 1.0), ("wordmark@2x.png", 2.0), ("wordmark@3x.png", 3.0)] {
            let th = Int((points * scale).rounded()), tw = Int((Double(bw) / Double(bh) * points * scale).rounded())
            let c = CGContext(data: nil, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.interpolationQuality = .high
            c.draw(picture, in: CGRect(x: 0, y: 0, width: tw, height: th))
            let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3] + "/" + name) as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(dst, c.makeImage()!, nil); CGImageDestinationFinalize(dst)
            print("\(name) \(tw) x \(th)")
        }
    }
}
