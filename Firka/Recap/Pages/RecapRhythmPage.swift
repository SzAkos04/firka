import SwiftUI

/// The week's fives by day, the best day in colour.
struct RecapRhythmPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.rhythm, recap), on: on) {
                if let r = recap.rhythm { RecapColumns(columns: Self.columns(r), on: on, after: 0.6).frame(minHeight: 170, idealHeight: 230, maxHeight: 300) }
            }
        }
    }

    /// Monday to Friday, and the weekend only when there were fives on it.
    static func columns(_ r: YearRecap.Rhythm) -> [RecapColumns.Column] {
        let days = ["hétfő", "kedd", "szerda", "csüt.", "péntek", "szomb.", "vas."]
        return zip(days, r.week).enumerated().filter { $0.offset < 5 || $0.element.1 > 0 }.map { i, day in
            .init(label: day.0, count: day.1, grade: (i + 1) % 7 + 1 == r.weekday ? 5 : nil)
        }
    }
}
