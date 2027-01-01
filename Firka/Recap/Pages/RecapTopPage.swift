import SwiftUI

/// The best subject is told and stands on its card; the next ones under it.
struct RecapTopPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    /// Over the ones after the first.
    static func heading(_ top: [YearRecap.Score]) -> String {
        top.allSatisfy { $0.average.hundredths >= 350 } ? "Ezekben is erős voltál" : "Utána ezek jöttek"
    }

    /// Under the first one's name; none of its grades a five: no line.
    static func fivesLine(_ first: YearRecap.Score) -> String? { first.fives > 0 ? "\(first.fives) ötös az évben" : nil }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.top, recap), on: on, pictured: RecapCopy.pictured(.top, recap)) {
                Places(top: recap.top, on: on)
            }
        }
    }
}

/// The card, then the list; closer together on a small phone.
private struct Places: View {
    let top: [YearRecap.Score]
    let on: Bool
    @Environment(\.recapSmall) private var small

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let first = top.first { FirstPlace(score: first).rises(on, after: 1.4) }
            Text(RecapTopPage.heading(top)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft)
                .padding(.top, small ? 10 : 22).padding(.bottom, small ? 6 : 10)
                .rises(on, after: 1.6)
            ForEach(Array(top.dropFirst().enumerated()), id: \.offset) { i, s in
                VStack(spacing: 0) {
                    Rectangle().fill(RecapLook.rail).frame(height: 1)
                    HStack(spacing: 12) {
                        Text(s.subject.name).font(.system(small ? .body : .title3, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                        RecapPill(text: s.average.hu2, grade: Rounding().grade(s.average))
                    }
                    .padding(.vertical, small ? 5 : 11)
                }
                .rises(on, after: 1.8 + 0.12 * Double(i))
            }
        }
    }
}

/// The one the page is about, its average larger than the others'; under the name at the accessibility sizes.
private struct FirstPlace: View {
    let score: YearRecap.Score
    @Environment(\.recapSmall) private var small
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: small ? 1 : 4) {
                Text("Az első helyed").font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft)
                Text(score.subject.name).font(.recap(small ? .title3 : .title2)).lineLimit(small ? 2 : 3).minimumScaleFactor(0.6)
                if let line = RecapTopPage.fivesLine(score) { Text(line).font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RecapPill(text: score.average.hu2, grade: Rounding().grade(score.average), size: small ? 26 : 34)
        }
        .padding(.horizontal, small ? 18 : 22).padding(.vertical, small ? 8 : 22)
        .modifier(RecapCardGround())
    }
}
