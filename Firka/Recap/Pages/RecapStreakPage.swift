import SwiftUI

/// The longest run of fives, dropping one after the other onto a pile at the bottom of the screen.
struct RecapStreakPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let s = recap.streak { page(s) }
    }

    private func page(_ s: YearRecap.Streak) -> some View {
        let line = RecapCopy.line(.streak, recap), dates = Self.dates(s.from, s.to)
        return RecapStage(motion: motion) { on in
            RecapSheet {
                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        RecapCounter(value: Double(s.length), on: on)
                            .font(.system(size: s.length < 10 ? 230 : s.length < 100 ? 128 : 85, weight: .black, design: .rounded))
                            .padding(.vertical, -20)
                        Text("ötös\negymás\nután").font(.system(size: 34, weight: .heavy, design: .rounded)).multilineTextAlignment(.leading)
                    }
                    .fixedSize()
                    Text(dates).font(.recapTitle).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6)
                        .opacity(on ? 1 : 0).enters(on, after: 1.4, .easeOut(duration: 0.4))
                    RecapPunchline(text: line, on: on, after: 1.8)
                    pile(s.length, on).frame(minHeight: 130, idealHeight: 150, maxHeight: 340)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.length) ötös egymás után, \(dates) \(line)")
            }
        }
    }

    private func pile(_ count: Int, _ on: Bool) -> some View {
        GeometryReader { room in
            let grid = RecapGrid(count, in: room.size, largest: 92)
            let left = (room.size.width - Double(min(grid.columns, count)) * grid.side) / 2
            ForEach(0..<count, id: \.self) { i in
                RecapGradeTile(grade: 5, size: grid.side * 0.56).padding(grid.side * 0.05)
                    .frame(width: grid.side, height: grid.side)
                    .rotationEffect(.degrees(on ? [-4, 3, -2, 5, -3, 2, 4][i % 7] : 90))
                    .position(x: left + (Double(i % grid.columns) + 0.5) * grid.side,
                              y: room.size.height - (Double(i / grid.columns) + 0.5) * grid.side)
                    .offset(y: on ? 0 : -900).enters(on, after: Self.delay(i, of: count), .spring(duration: 0.5, bounce: 0.25))
            }
        }
    }

    /// When the `i`th five drops: quicker in a long run.
    static func delay(_ i: Int, of count: Int) -> Double { Double(i) * min(0.14, 1.2 / Double(count)) }

    static func dates(_ from: Date, _ to: Date) -> String {
        Calendar.hu.isDate(from, inSameDayAs: to) ? from.hu("MMMd") : "\(from.hu("MMMd")) – \(to.hu("MMMd"))"
    }
}
