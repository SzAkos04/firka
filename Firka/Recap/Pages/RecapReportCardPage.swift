import SwiftUI

/// The final grades, with an arrow where one changed since the half-year.
struct RecapReportCardPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.reportCard, recap), on: on, whole: false) {
                RecapFinals(finals: recap.reportCard, on: on)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.spoken(recap))
            }
        }
    }

    /// 1 up, −1 down against the half-year grade; 0: unchanged, or nothing to compare.
    static func step(_ f: YearRecap.Final) -> Int {
        guard let level = f.level, let half = f.half else { return 0 }
        return (level - half).signum()
    }

    /// When a subject comes.
    static func delay(_ i: Int, of count: Int) -> Double { 0.35 + Double(i) * min(0.12, 1.6 / Double(max(count, 1))) }

    static func spoken(_ r: YearRecap) -> String {
        r.reportCard.map { f in
            "\(f.subject.name): \(f.shown)" + (step(f) == 0 ? "" : ", félévkor \(f.half!)") + (f.shown.hasSuffix(".") ? "" : ".")
        }.joined(separator: " ")
    }
}

private struct RecapFinals: View {
    let finals: [YearRecap.Final]
    let on: Bool
    @Environment(\.recapSmall) private var small
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(finals.enumerated()), id: \.offset) { i, f in
                if i > 0 { Rectangle().fill(RecapLook.rail).frame(height: 1) }
                row(f).padding(.vertical, small ? 2.5 : 6.5).rises(on, after: RecapReportCardPage.delay(i, of: finals.count))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, small ? 4 : 8)
        .modifier(RecapCardGround()).rises(on, after: 0.2)
    }

    @ViewBuilder private func row(_ f: YearRecap.Final) -> some View {
        let large = typeSize.isAccessibilitySize
        let name = Text(f.subject.name).font(.system(small ? .subheadline : .body, weight: .semibold)).lineLimit(large ? nil : 2).minimumScaleFactor(0.8)
        // a teacher's own sentences go under the subject, whole
        if f.level == nil, large || f.shown.count > 24 {
            VStack(alignment: .leading, spacing: 2) { name; Text(f.shown).font(.subheadline).foregroundStyle(RecapLook.soft).fixedSize(horizontal: false, vertical: true) }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                name.frame(maxWidth: .infinity, alignment: .leading)
                if RecapReportCardPage.step(f) != 0 {
                    Image(systemName: RecapReportCardPage.step(f) > 0 ? "arrow.up" : "arrow.down").font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(RecapReportCardPage.step(f) > 0 ? RecapLook.line : RecapLook.soft)
                }
                RecapPill(text: f.shown, grade: f.level, size: large ? 24 : small ? 13 : 16)
            }
        }
    }
}
