import SwiftUI

/// What Kockás füzet draws by hand. Fixed shapes, not random ones: a number stays circled the same way.
enum Pen {
    /// The paper's lines on a page whose corner is at `from` on the screen: squares of 20 pt.
    static func squares(_ size: CGSize, from: CGPoint) -> Path {
        func first(_ at: CGFloat, _ origin: CGFloat) -> CGFloat {
            let r = (at - origin).truncatingRemainder(dividingBy: 20)
            return r < 0 ? r + 20 : r
        }
        return Path { p in
            for x in stride(from: first(7.5, from.x), to: size.width, by: 20) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: first(4.5, from.y), to: size.height, by: 20) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
        }
    }

    /// A stroke of the marker, its ends uneven.
    static func marker(in r: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(2.2, 5.5), (97.5, 2.2), (99.2, 10), (98.2, 18), (99.3, 26.5), (52, 27.6), (1.5, 28.8), (0.7, 20), (1.9, 13)]
        return Path { p in
            p.addLines(points.map { CGPoint(x: r.minX + $0.0 / 100 * r.width, y: r.minY + $0.1 / 30 * r.height) })
            p.closeSubpath()
        }
    }

    struct Mark: Shape { func path(in r: CGRect) -> Path { marker(in: r) } }

    /// A circle drawn round something, a little more than one and a half times.
    struct Ring: Shape {
        func path(in r: CGRect) -> Path {
            let x = r.midX, y = r.midY, k: CGFloat = 0.5523
            func lap(_ p: inout Path, _ a: CGFloat, _ b: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ t: CGFloat) {
                func to(_ ex: CGFloat, _ ey: CGFloat, _ c1: (CGFloat, CGFloat), _ c2: (CGFloat, CGFloat)) {
                    p.addCurve(to: CGPoint(x: x + ex, y: y + ey), control1: CGPoint(x: x + c1.0, y: y + c1.1), control2: CGPoint(x: x + c2.0, y: y + c2.1))
                }
                to(a + dx, -2, (-a * k + dx, -b + dy), (a * k, -b - 1))
                to(dx, b, (a + 1, b * k), (a * k, b + dy))
                to(-a + dx, dy, (-a * k, b), (-a - dx, b * k))
                to(-a * 0.1, -b + dy, (-a, -b * k), (-a * k * t, -b - dy))
            }
            let a = r.width / 2 - 3, b = r.height / 2 - 3
            return Path { p in
                p.move(to: CGPoint(x: x - a * 0.55, y: y - b * 0.7))
                lap(&p, a, b, 0, 0, 1)
                lap(&p, a + 2.5, b + 2, -2, 2.4, 0.8)
            }
        }
    }

    // MARK: A lesson's minutes

    /// The columns of the two rows of squares: one to a minute; to two minutes in a lesson over an hour, so that they stay
    /// wide enough to be seen.
    static func columns(_ minutes: Int) -> Int { minutes > 60 ? (minutes + 1) / 2 : max(minutes, 1) }
    /// Both rows' height at a width: squares, but never lower or higher than a line of writing.
    static func minuteHeight(_ minutes: Int, width: CGFloat) -> CGFloat { min(max(2 * width / CGFloat(columns(minutes)), 14), 20) + 3 }

    static func minuteSquares(_ minutes: Int, in size: CGSize) -> Path {
        let n = columns(minutes), step = size.width / CGFloat(n)
        return Path { p in
            for i in 0...n { p.move(to: CGPoint(x: CGFloat(i) * step, y: 1)); p.addLine(to: CGPoint(x: CGFloat(i) * step, y: size.height - 1)) }
            for y in [1, size.height / 2, size.height - 1] { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
        }
    }

    /// Over the squares of the whole lesson, evenly from left to right: trimmed to a share of its length it covers that
    /// share of the minutes, and grows without moving.
    struct Scribble: Shape {
        let minutes: Int

        func path(in r: CGRect) -> Path {
            let turns = max(Int(r.width / 4.8), 2), step = r.width / CGFloat(turns)
            return Path { p in
                p.move(to: CGPoint(x: r.minX + 1, y: r.maxY - 3))
                for i in 1...turns {
                    let up = i % 2 == 1
                    let y = up ? r.minY + 1.5 + CGFloat(i * 7 % 3) * 0.6 : r.maxY - 1.5 - CGFloat(i * 5 % 3) * 0.7
                    p.addLine(to: CGPoint(x: min(r.minX + CGFloat(i) * step + (up ? 2.5 : -1), r.maxX), y: y))
                }
            }
        }
    }

    /// Its children one over the other, as wide as there is room and as high as the squares need.
    struct MinuteLayout: Layout {
        let minutes: Int
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let w = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 100, height: 20)).width
            return CGSize(width: w, height: Pen.minuteHeight(minutes, width: w))
        }
        func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for s in subviews { s.place(at: b.origin, proposal: ProposedViewSize(b.size)) }
        }
    }
}

/// The marker behind each line of a text, a little wider than it.
private struct Marked: TextRenderer {
    let reach: CGFloat
    var displayPadding: EdgeInsets { EdgeInsets(top: 2, leading: reach, bottom: 2, trailing: reach) }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout { ctx.fill(Pen.marker(in: line.typographicBounds.rect.insetBy(dx: -reach, dy: 0)), with: .color(Kockas.marker)) }
        for line in layout { ctx.draw(line) }
    }
}

extension View {
    /// Highlighted: what is on now, and today.
    func marked(reach: CGFloat) -> some View { textRenderer(Marked(reach: reach)).foregroundStyle(Kockas.onMarker) }
}
