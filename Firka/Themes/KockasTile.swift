import SwiftUI

/// Kockás füzet's card: each row a tile, the paper between them; the section's outer corners round, the inner ones hardly.
/// It finds its place in the section from its cell, as `CardBackground.Card` finds the finger.
struct Tile: UIViewRepresentable {
    static let gap: CGFloat = 3
    /// Whether this tile has the row's upper and lower edge: the lesson card is several in one row.
    var top = true, bottom = true
    @Environment(\.theme) private var theme

    func makeUIView(context: Context) -> Sheet { Sheet() }
    func updateUIView(_ v: Sheet, context: Context) {
        v.fill = UIColor(theme.style.card)
        v.edges = (top, bottom)
    }

    /// Its shape in a row: `first` and `last` in its section, `top` and `bottom` in its row.
    static func shape(_ size: CGSize, first: Bool, last: Bool, top: Bool = true, bottom: Bool = true) -> Path {
        // half of the gap in each of the two rows beside it; between the tiles of one row the row leaves it
        let above = top && !first ? gap / 2 : 0, below = bottom && !last ? gap / 2 : 0
        let r = CGRect(x: 0, y: above, width: size.width, height: max(size.height - above - below, 0))
        let up: CGFloat = top && first ? 24 : 6, down: CGFloat = bottom && last ? 24 : 6
        return UnevenRoundedRectangle(topLeadingRadius: up, bottomLeadingRadius: down, bottomTrailingRadius: down, topTrailingRadius: up).path(in: r)
    }

    /// Drawn in its shape, not cut out of a rectangle by a mask: that would have every row drawn apart on every frame of a scroll.
    final class Sheet: UIView {
        let card = CAShapeLayer()
        /// iOS's highlight under the finger, as `CardBackground.Card`'s.
        let press = CAShapeLayer()
        var fill = UIColor.clear { didSet { color() } }
        private weak var cell: UICollectionViewCell?
        private weak var list: UICollectionView?
        private var watching: [NSKeyValueObservation] = []
        private(set) var place = (first: true, last: true)
        var edges = (top: true, bottom: true) { didSet { if edges != oldValue { setNeedsLayout() } } }

        override init(frame: CGRect) {
            super.init(frame: frame)
            press.opacity = 0
            layer.addSublayer(card)
            layer.addSublayer(press)
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.color() }
        }
        required init?(coder: NSCoder) { fatalError("not from a nib") }

        /// A layer's colour is one of the light or the dark one, at once as a view's.
        private func color() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            card.fillColor = fill.resolvedColor(with: traitCollection).cgColor
            press.fillColor = UIColor.label.withAlphaComponent(0.16).resolvedColor(with: traitCollection).cgColor
            CATransaction.commit()
        }

        private func show(_ on: Bool) {
            guard press.opacity != (on ? 1 : 0) else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(on ? 0 : 0.3)
            press.opacity = on ? 1 : 0
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let above = sequence(first: self as UIView, next: \.superview)
            cell = above.lazy.compactMap { $0 as? UICollectionViewCell }.first
            list = above.lazy.compactMap { $0 as? UICollectionView }.first
            // a row that comes or goes makes another one the first or the last: the list's height or the row's own place changes
            let look = { [weak self] in MainActor.assumeIsolated { self?.look() } }
            watching = window == nil ? [] : [list?.observe(\.contentSize) { _, _ in look() }, cell?.layer.observe(\.position) { _, _ in look() }].compactMap { $0 }
                + [\UICollectionViewCell.isHighlighted, \.isSelected].compactMap { key in
                    cell?.observe(key, options: .initial) { [weak self] cell, _ in MainActor.assumeIsolated { self?.show(cell.isHighlighted || cell.isSelected) } }
                }
            color()
            find()
        }

        /// Once the list has settled what is where.
        private func look() { DispatchQueue.main.async { [weak self] in self?.find() } }

        private func find() {
            guard let list, let cell, let at = list.indexPath(for: cell) ?? list.indexPathForItem(at: cell.center),
                  at.section < list.numberOfSections else { return }
            let now = (first: at.item == 0, last: at.item == list.numberOfItems(inSection: at.section) - 1)
            if now != place { place = now; setNeedsLayout() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            find()
            let path = Tile.shape(bounds.size, first: place.first, last: place.last, top: edges.top, bottom: edges.bottom).cgPath
            for l in [card, press] { (l.frame, l.path) = (bounds, path) }
        }
    }
}
