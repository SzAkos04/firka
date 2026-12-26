import SwiftUI

/// The longest run of fives, laid out one after the other.
struct RecapStreakPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let s = recap.streak { page(s) }
    }

    private func page(_ s: YearRecap.Streak) -> some View {
        let dates = Self.dates(s.from, s.to)
        return RecapStage(motion: motion) { on in
            RecapPoster(spoken: "\(s.length) ötös egymás után, \(dates)", line: RecapCopy.line(.streak, recap), on: on, after: 1.8) {
                HStack(alignment: .center, spacing: 14) {
                    RecapCounter(value: Double(s.length), on: on).font(.recapHero(s.length < 10 ? 220 : s.length < 100 ? 170 : 120)).foregroundStyle(Plakat.yellow)
                        .padding(.vertical, -26)
                    Text("ötös\negymás\nután").font(.system(size: 34, weight: .heavy))
                }
                .fixedSize()
                Text(dates).font(.recapTitle).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6)
                    .opacity(on ? 1 : 0).enters(on, after: 1.4, .easeOut(duration: 0.4))
                pile(s.length, on).frame(minHeight: 130, idealHeight: 150, maxHeight: 340).padding(.top, 20)
            }
        }
    }

    private func pile(_ count: Int, _ on: Bool) -> some View {
        GeometryReader { room in
            let grid = RecapGrid(count, in: room.size, largest: 84)
            ForEach(0..<count, id: \.self) { i in
                RecapGradeTile(grade: 5, size: grid.side * 0.56).padding(.trailing, grid.side * 0.08).padding(.bottom, grid.side * 0.08)
                    .frame(width: grid.side, height: grid.side)
                    .position(x: (Double(i % grid.columns) + 0.5) * grid.side, y: (Double(i / grid.columns) + 0.5) * grid.side)
                    .opacity(on ? 1 : 0).offset(y: on ? 0 : 60).enters(on, after: Self.delay(i, of: count))
            }
        }
    }

    /// When the `i`th five comes: quicker in a long run.
    static func delay(_ i: Int, of count: Int) -> Double { Double(i) * min(0.14, 1.2 / Double(count)) }

    static func dates(_ from: Date, _ to: Date) -> String {
        Calendar.hu.isDate(from, inSameDayAs: to) ? from.hu("MMMd") : "\(from.hu("MMMd")) – \(to.hu("MMMd"))"
    }
}
