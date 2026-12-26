import SwiftUI

/// The week in words, its best day the largest; under it the busiest month.
struct RecapRhythmPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let r = recap.rhythm { page(r) }
    }

    private func page(_ r: YearRecap.Rhythm) -> some View {
        let days = Self.week(best: r.weekday)
        return RecapStage(motion: motion) { on in
            RecapPoster(spoken: "A legjobb napod a \(Self.name(r.weekday)): \(r.weekdayFives) ötös. A legsűrűbb hónapod: \(r.month.hu("MMMM")), \(r.monthGrades) jegy.",
                        line: RecapCopy.line(.rhythm, recap), on: on, after: 1.6) {
                ForEach(Array(days.enumerated()), id: \.element) { i, day in
                    let name = Text(Self.name(day).capitalizedFirst).lineLimit(1).minimumScaleFactor(0.4)
                    if day == r.weekday {
                        VStack(alignment: .leading, spacing: 0) {
                            name.font(.recapHero(104)).foregroundStyle(Plakat.yellow).padding(.vertical, -10)
                            Text("\(r.weekdayFives) ötössel a legjobb napod").font(.recapBody).padding(.bottom, 8)
                        }
                        .opacity(on ? 1 : 0).offset(x: on ? 0 : -500).enters(on, after: 0.7)
                    } else {
                        name.font(.recapHero(days.count > 5 ? 26 : 36)).opacity(on ? 0.7 : 0).enters(on, after: 0.1 * Double(i))
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(.white.opacity(0.3)).frame(height: 1).padding(.vertical, 12)
                    Text("\(r.month.hu("MMMM").capitalizedFirst): \(r.monthGrades) jegy").font(.recapTitle).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6)
                    Text("Ez volt a legsűrűbb hónapod.").font(.recapBody).fixedSize(horizontal: false, vertical: true)
                }
                .opacity(on ? 1 : 0).enters(on, after: 1.2)
            }
        }
    }

    /// Weekday numbers from Monday; Saturday and Sunday only when the best day is one of them.
    static func week(best: Int) -> [Int] { [2, 3, 4, 5, 6] + ([1, 7].contains(best) ? [7, 1] : []) }
    static func name(_ weekday: Int) -> String { Calendar.hu.weekdaySymbols[weekday - 1] }
}
