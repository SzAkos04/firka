import SwiftUI
import Testing
@testable import Firka

@MainActor @Observable private final class Rows { var ids = [1, 2, 3] }

@Suite("Kockás füzet")
struct KockasTests {
    /// The first line crossing from the left and from the top, in the page's own points.
    private func first(_ from: CGPoint) -> CGPoint {
        var x: CGFloat = 1000, y: CGFloat = 1000
        Pen.squares(CGSize(width: 100, height: 100), from: from).forEach { if case .move(let p) = $0 { if p.y == 0, p.x > 0 { x = min(x, p.x) }; if p.x == 0, p.y > 0 { y = min(y, p.y) } } }
        return CGPoint(x: x, y: y)
    }

    @Test("the paper of two pages, one lower on the screen, is one sheet", arguments: [0, 13, 197.5, -8] as [CGFloat])
    func paper(_ down: CGFloat) {
        let page = first(.zero), lower = first(CGPoint(x: 0, y: down))
        #expect(page == CGPoint(x: 7.5, y: 4.5) && lower.x == page.x)
        #expect(((lower.y + down - page.y) / 20).truncatingRemainder(dividingBy: 1) == 0, "\(lower)")
        #expect(lower.y >= 0 && lower.y < 20)
    }

    @Test("a tile's corners and gaps by its place: round outside, the paper between two rows is 3 pt")
    func tile() {
        let size = CGSize(width: 300, height: 60)
        func box(_ first: Bool, _ last: Bool, top: Bool = true, bottom: Bool = true) -> CGRect { Tile.shape(size, first: first, last: last, top: top, bottom: bottom).boundingRect }
        #expect(box(true, true).height == 60, "the only row fills its place")
        #expect(box(true, false).maxY == 58.5 && box(true, false).minY == 0)
        #expect(box(false, false).minY == 1.5 && box(false, false).maxY == 58.5)
        #expect(box(false, true).minY == 1.5 && box(false, true).maxY == 60)
        #expect(box(false, false, top: false, bottom: false).height == 60, "inside a row it leaves the gap to the row")
        // a point 5 pt in from the corner: outside a round one, inside the others
        let at = CGPoint(x: 4, y: 4), low = CGPoint(x: 4, y: 56)
        #expect(!Tile.shape(size, first: true, last: false).contains(at) && Tile.shape(size, first: true, last: false).contains(low))
        #expect(Tile.shape(size, first: false, last: true).contains(at) && !Tile.shape(size, first: false, last: true).contains(low))
        #expect(Tile.shape(size, first: true, last: true, top: false).contains(at), "the card's second tile isn't the row's upper edge")
    }

    @Test("rows that come and go hand on the round corners, and the others keep theirs")
    @MainActor func places() async throws {
        struct Page: View {
            let rows: Rows
            var body: some View { ThemeList { Section("Mai órák") { ForEach(rows.ids, id: \.self) { Text("\($0). óra") } }; Section { Text("alatta") } }.environment(\.theme, .kockas) }
        }
        let rows = Rows(), scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Page(rows: rows))
        window.isHidden = false
        defer { window.isHidden = true }
        func places() -> [String] {
            func sheets(_ v: UIView) -> [Tile.Sheet] { (v as? Tile.Sheet).map { [$0] } ?? v.subviews.flatMap(sheets) }
            return sheets(window).filter { sequence(first: $0 as UIView, next: \.superview).allSatisfy { !$0.isHidden && $0.alpha > 0 } }
                .sorted { $0.convert(CGPoint.zero, to: window).y < $1.convert(CGPoint.zero, to: window).y }.map { ($0.place.first ? "f" : "-") + ($0.place.last ? "l" : "-") }
        }
        for (ids, want) in [([1, 2, 3], ["f-", "--", "-l", "fl"]), ([1, 2], ["f-", "-l", "fl"]), ([2], ["fl", "fl"]), ([0, 2, 5], ["f-", "--", "-l", "fl"])] {
            withAnimation(.snappy(duration: 0.1)) { rows.ids = ids }
            for _ in 0..<30 where places() != want { try await Task.sleep(for: .milliseconds(100)) }
            #expect(places() == want, "\(ids)")
        }
    }

    /// A mask has every row drawn apart, on every frame of a scroll: too much for an older phone.
    @Test("a tile is drawn in its shape, not cut out by a mask, and in the card's colour of the appearance")
    @MainActor func tileWithoutMask() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), window = UIWindow(windowScene: scene)
        let v = Tile.Sheet(frame: CGRect(x: 0, y: 0, width: 300, height: 60))
        v.fill = UIColor(ThemeStyle.kockas.card)
        window.addSubview(v)
        window.isHidden = false
        defer { window.isHidden = true }
        for style in [UIUserInterfaceStyle.light, .dark] {
            window.overrideUserInterfaceStyle = style
            window.layoutIfNeeded()
            let want = UIColor(ThemeStyle.kockas.card).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).cgColor
            for _ in 0..<50 where v.card.fillColor != want { try await Task.sleep(for: .milliseconds(20)) }
            #expect(v.card.fillColor == want, "\(style.rawValue)")
        }
        #expect(v.layer.mask == nil && v.layer.sublayers?.allSatisfy { $0.mask == nil } == true)
        #expect(v.card.path?.boundingBox == Tile.shape(CGSize(width: 300, height: 60), first: true, last: true).boundingRect && v.press.path == v.card.path)
        #expect(v.press.opacity == 0)
        // the highlight follows its cell's
        let cell = UICollectionViewCell(frame: v.frame)
        v.removeFromSuperview()
        cell.contentView.addSubview(v)
        window.addSubview(cell)  // they come together, as in a list
        cell.isHighlighted = true
        #expect(v.press.opacity == 1)
        cell.isHighlighted = false
        #expect(v.press.opacity == 0)
    }

    @Test("a square's column to a minute, to two in a long lesson; as high as a line of writing whatever the length")
    func minutes() {
        #expect(Pen.columns(45) == 45 && Pen.columns(60) == 60 && Pen.columns(90) == 45 && Pen.columns(61) == 31 && Pen.columns(0) == 1)
        #expect(abs(Pen.minuteHeight(45, width: 346) - 18.4) < 0.1, "the design's")
        for all in [0, 1, 10, 45, 60, 90, 180] { #expect((17...23).contains(Pen.minuteHeight(all, width: 307)), "\(all)") }
    }

    @Test("the scribble covers the passed minutes' share, stays in its squares and doesn't move as it grows")
    func scribble() {
        let r = CGRect(x: 0, y: 0, width: 346, height: 18.4), all = Pen.Scribble(minutes: 45).path(in: r)
        #expect(r.contains(all.boundingRect), "\(all.boundingRect)")
        var before: CGFloat = 0
        for passed in 1...45 {
            let end = all.trimmedPath(from: 0, to: Double(passed) / 45).boundingRect.maxX
            #expect(abs(end - r.width * CGFloat(passed) / 45) < 7, "\(passed): \(end)")
            #expect(end >= before)
            before = end
        }
        #expect(all.trimmedPath(from: 0, to: 0).boundingRect.width < 1, "nothing at the bell")
    }

    @Test("the pen's circle goes round what it stands on, hardly out of its place", arguments: [CGSize(width: 134, height: 78), CGSize(width: 72, height: 70), CGSize(width: 49, height: 70)])
    func ring(_ size: CGSize) {
        let r = CGRect(origin: .zero, size: size), box = Pen.Ring().path(in: r).boundingRect
        #expect(r.insetBy(dx: -6, dy: -4).contains(box), "\(box)")
        #expect(box.width > size.width - 8 && box.height > size.height - 8)
    }

    @Test("Jegyek's two averages share a tile; one alone, a subject's facts and large text have lines of their own")
    func shares() {
        #expect(Kockas.AverageTop.shares(facts: 2, counts: 5, large: false))
        #expect(!Kockas.AverageTop.shares(facts: 1, counts: 5, large: false) && !Kockas.AverageTop.shares(facts: 3, counts: 0, large: false))
        #expect(!Kockas.AverageTop.shares(facts: 2, counts: 0, large: false) && !Kockas.AverageTop.shares(facts: 2, counts: 5, large: true))
    }

    @Test("its own colours read on what they stand on", arguments: ThemeTests.modes)
    func contrast(_ mode: UIUserInterfaceStyle) {
        let s = ThemeStyle.kockas, c = ColorTests()
        for (what, a, b, least) in [("marked text", Kockas.onMarker, Kockas.marker, 4.5), ("ink on a tile", Kockas.ink, s.card, 4.5), ("ink on the paper", Kockas.ink, s.background, 4.5),
                                    ("a substitute", Kockas.changed, s.card, 4.5), ("its symbol", Kockas.changed, Kockas.changedWash, 3), ("a cancelled one's", .cancelled, Kockas.cancelledWash, 3),
                                    ("a setting's", s.accent, Kockas.wash, 3), ("the pen", Kockas.pen, s.card, 4.5), ("second text over a line of the paper", s.second, Kockas.grid, 4.5)] {
            #expect(c.contrast(a, b, mode) >= least, "\(what): \(c.contrast(a, b, mode))")
        }
    }
}
