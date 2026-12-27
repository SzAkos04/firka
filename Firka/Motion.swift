#if DEBUG
import UIKit

// UI tests (testMotion…): what the screen does during a movement, frame by frame. XCTest's own screenshots come ten times a
// second, too few for a fade of 0.2 s. FIRKA_MOTION=<folder>: at "firka.motion.start" the app watches its window until it
// has come to rest, writes what it saw into the folder (last.json, last.png), and says "firka.motion.done".

/// What a movement looked like, in numbers.
struct Motion: Codable, Equatable {
    /// Small pictures of the window, three bytes a pixel, all of one size, and when each was taken.
    struct Frame { var time: Double, pixels: [UInt8] }

    var frames = 0
    /// From the first change to the last one.
    var seconds = 0.0
    /// The share of the picture that is another at the end.
    var change = 0.0
    /// The largest step from one frame to the next, as a share of all the steps: 1 is a cut, not a movement.
    var largestStep = 0.0
    /// The way through all the frames against the straight one from the first to the last: a fade's is 1, one that shows
    /// something else in between is longer.
    var way = 1.0
    /// The most of the picture that was, at one moment, neither the first nor the last nor between them.
    var foreign = 0.0
    /// How many pictures had more than an eighth of such.
    var strange = 0
    /// The longest time without a new picture while it moved.
    var longestGap = 0.0
    var restless = false
    /// The last picture, to compare with.
    var end: [UInt8] = []

    /// Colours this close are the same: glass and antialiasing never come out twice alike.
    static let same = 14

    /// Plain loops over the memory here and in `foreign`: this is a debug build, and the app is watched while they run.
    static func distance(_ a: [UInt8], _ b: [UInt8]) -> Double {
        let n = min(a.count, b.count), same = Self.same
        let sum = a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b -> Int in
                guard n > 0, memcmp(a.baseAddress!, b.baseAddress!, n) != 0 else { return 0 }
                let p = a.baseAddress!, q = b.baseAddress!
                var sum = 0, i = 0
                while i < n {
                    let d = Int(p[i]) - Int(q[i])
                    if d > same { sum += d } else if -d > same { sum -= d }
                    i += 1
                }
                return sum
            }
        }
        return Double(sum) / Double(max(a.count, 1) * 255)
    }
    /// The share of pixels that differ.
    static func differing(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var n = 0
        for p in stride(from: 0, to: min(a.count, b.count) - 2, by: 3) where (0..<3).contains(where: { abs(Int(a[p + $0]) - Int(b[p + $0])) > same }) { n += 1 }
        return Double(n) / Double(max(a.count / 3, 1))
    }

    /// The share of pixels that are neither as in the first picture nor as in the last, nor between them.
    private static func foreign(_ f: [UInt8], _ first: [UInt8], _ last: [UInt8]) -> Double {
        let count = min(f.count, first.count, last.count), slack = same * 2
        let n = f.withUnsafeBufferPointer { f in
            first.withUnsafeBufferPointer { first in
                last.withUnsafeBufferPointer { last -> Int in
                    guard count > 2 else { return 0 }
                    let v = f.baseAddress!, a = first.baseAddress!, b = last.baseAddress!
                    var n = 0, p = 0
                    while p < count - 2 {
                        var c = p
                        while c < p + 3 {
                            let x = Int(v[c]), y = Int(a[c]), z = Int(b[c])
                            if x < y - slack && x < z - slack || x > y + slack && x > z + slack { n += 1; break }
                            c += 1
                        }
                        p += 3
                    }
                    return n
                }
            }
        }
        return Double(n) / Double(max(f.count / 3, 1))
    }

    /// `steps`: the distance from each frame to the next one, if it is known.
    init(_ all: [Frame], steps known: [Double]? = nil, restless: Bool = false) {
        self.restless = restless
        frames = all.count
        guard let first = all.first, let last = all.last else { return }
        end = last.pixels
        change = Self.differing(first.pixels, last.pixels)
        let steps = known ?? zip(all, all.dropFirst()).map { Self.distance($0.pixels, $1.pixels) }
        guard let from = steps.firstIndex(where: { $0 > 0 }), let to = steps.lastIndex(where: { $0 > 0 }) else { return }
        seconds = all[to + 1].time - all[from].time
        let total = steps.reduce(0, +)
        largestStep = (steps.max() ?? 0) / total
        let straight = Self.distance(first.pixels, last.pixels)
        way = straight > 0 ? total / straight : 1000  // back where it began; JSON has no infinity
        longestGap = (from...to).map { all[$0 + 1].time - all[$0].time }.max() ?? 0
        let foreigns = all[from...to].map { Self.foreign($0.pixels, first.pixels, last.pixels) }
        foreign = foreigns.max() ?? 0
        strange = foreigns.count { $0 > 0.125 }
    }

    init() {}
}

@MainActor final class MotionRecorder: NSObject {
    static let shared = MotionRecorder()
    private static let size = CGSize(width: 70, height: 152)
    /// At rest after this long without a change; given up after `limit`.
    private static let rest = 0.2, limit = 4.0
    /// ...and so many pictures: the app may have been busy with what comes next.
    private static let still = 12

    private var folder: URL?
    private var link: CADisplayLink?
    private var frames: [Motion.Frame] = []
    private var pictures: [CGImage] = []
    private var steps: [Double] = []
    private var onTime = 0, tick = 0.0, asked = 0.0
    private var began = 0.0, changed = 0.0, moved = false, unchanged = 0

    static func prepare() {
        guard shared.folder == nil, let path = ProcessInfo.processInfo.environment["FIRKA_MOTION"] else { return }
        shared.folder = URL(fileURLWithPath: path)
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            MainActor.assumeIsolated { MotionRecorder.shared.start() }
        }, "firka.motion.start" as CFString, nil, .deliverImmediately)
    }

    private func start() {
        link?.invalidate()
        (frames, pictures, steps, moved) = ([], [], [], false)
        // not taken for this one's if it can't be written
        for old in ["last.json", "last.png"] { if let folder { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) } }
        (onTime, tick, asked) = (0, 0, CACurrentMediaTime())
        let l = CADisplayLink(target: self, selector: #selector(keepsUp))
        l.add(to: .main, forMode: .common)
        link = l
    }

    /// Still busy with what the last movement brought, the app would drop the first pictures of this one, which looks like a cut: it
    /// begins once six in a row came on time.
    @objc private func keepsUp(_ l: CADisplayLink) {
        onTime = l.timestamp - tick < l.duration * 1.5 ? onTime + 1 : 0
        tick = l.timestamp
        guard onTime >= 6 || CACurrentMediaTime() - asked > 1 else { return }
        l.invalidate()
        watch()
    }

    private func watch() {
        began = CACurrentMediaTime()
        changed = began
        take()
        let l = CADisplayLink(target: self, selector: #selector(take))
        l.add(to: .main, forMode: .common)
        link = l
        say("firka.motion.ready")
    }

    @objc private func take() {
        let now = CACurrentMediaTime()
        guard let window = UIApplication.shared.connectedScenes.lazy.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        // as it is on the screen, moving layers where they are
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
        let picture = UIGraphicsImageRenderer(size: Self.size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(origin: .zero, size: Self.size), afterScreenUpdates: false)
        }
        guard let image = picture.cgImage, let pixels = Self.pixels(image) else { return }
        if let last = frames.last?.pixels { steps.append(Motion.distance(last, pixels)) }
        if let step = steps.last, step > 0 { (changed, moved, unchanged) = (now, true, 0) } else { unchanged += 1 }
        frames.append(.init(time: now - began, pixels: pixels))
        pictures.append(image)
        // nothing yet: the finger is still to come
        let rests = moved && now - changed > Self.rest && unchanged >= Self.still
        if rests || now - began > Self.limit { finish(restless: moved && !rests) }
    }

    private static func pixels(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var out = [UInt8](); out.reserveCapacity(w * h * 3)
        for p in stride(from: 0, to: rgba.count, by: 4) { out.append(rgba[p]); out.append(rgba[p + 1]); out.append(rgba[p + 2]) }
        return out
    }

    private func finish(restless: Bool) {
        link?.invalidate()
        link = nil
        guard let folder else { return }
        let motion = Motion(frames, steps: steps, restless: restless)
        // the frames that moved, side by side, for the test's report
        let shown = frames.indices.filter { $0 == 0 || steps[$0 - 1] > 0 }.prefix(48)
        let columns = 12, cell = Self.size
        let rows = max((shown.count + columns - 1) / columns, 1)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows)), format: format).image { _ in
            for (n, i) in shown.enumerated() {
                UIImage(cgImage: pictures[i]).draw(at: CGPoint(x: cell.width * CGFloat(n % columns), y: cell.height * CGFloat(n / columns)))
            }
        }
        try? sheet.pngData()?.write(to: folder.appendingPathComponent("last.png"))
        try? JSONEncoder().encode(motion).write(to: folder.appendingPathComponent("last.json"))
        say("firka.motion.done")
    }

    private func say(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
}
#endif
