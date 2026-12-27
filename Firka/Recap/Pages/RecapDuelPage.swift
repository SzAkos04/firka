import SwiftUI

/// The student against the class average, subject by subject: a line for the average, and how far from it the student ended.
struct RecapDuelPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    /// The most subjects there is room for.
    nonisolated static let most = 10

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.duel, recap), on: on, pictured: RecapCopy.pictured(.duel, recap)) {
                if let d = recap.duel, !d.rows.isEmpty { RecapLeads(rows: d.rows, on: on) }
            }
        }
    }

    /// The largest lead first; of more than `most`, those with the largest differences.
    nonisolated static func shown(_ rows: [YearRecap.Duel.Row], most: Int) -> [YearRecap.Duel.Row] {
        rows.sorted { abs($0.lead) > abs($1.lead) }.prefix(most).sorted { $0.lead > $1.lead }
    }

    /// Where across the bars' room the class average's line stands (0…1): the longest bar of each side just fits.
    nonisolated static func line(_ rows: [YearRecap.Duel.Row]) -> Double {
        let ahead = max(rows.map(\.lead).max() ?? 0, 0), behind = max(-(rows.map(\.lead).min() ?? 0), 0)
        return ahead + behind == 0 ? 0.5 : behind / (ahead + behind)
    }
}

private struct RecapLeads: View {
    let rows: [YearRecap.Duel.Row]
    let on: Bool
    @Environment(\.recapSmall) private var small
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The rows grow with the text.
    @ScaledMetric(relativeTo: .footnote) private var scale = 1.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shown = RecapDuelPage.shown(rows, most: small ? 7 : RecapDuelPage.most), line = RecapDuelPage.line(shown)
        let span = shown.map(\.lead).max().map { max($0, 0) - min(shown.map(\.lead).min() ?? 0, 0) } ?? 0
        VStack(alignment: .leading, spacing: small ? 8 : 14) {
            Text(legend(cut: shown.count < rows.count)).font(.system(.subheadline, weight: .medium)).foregroundStyle(RecapLook.soft)
                .fixedSize(horizontal: false, vertical: true).rises(on, after: 0.5)
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { i, row in
                    let bar = bar(row.lead, line: line, span: span, after: 0.8 + 0.07 * Double(i)), value = value(row.lead)
                    let name = Text(row.subject.name).font(.system(small ? .footnote : .subheadline, weight: .semibold)).minimumScaleFactor(0.55)
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { name.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading); value.fixedSize() }
                            bar.frame(height: 24)
                        }
                        .padding(.vertical, 6)
                    } else {
                        HStack(spacing: 10) {
                            name.lineLimit(small ? 2 : 3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            bar.frame(maxWidth: .infinity)
                            value.lineLimit(1).minimumScaleFactor(0.7).frame(width: small ? 56 : 66, alignment: .trailing)
                        }
                        .frame(height: (small ? 28 : 38) * max(scale, 1))
                    }
                }
            }
            .rises(on, after: 0.6)
        }
    }

    private func legend(cut: Bool) -> String {
        let won = rows.contains { $0.lead > 0 }, lost = rows.contains { $0.lead < 0 }
        let says = won && lost ? "A vonal az osztályátlag: ami jobbra nyúlik, abban te voltál jobb."
            : won ? "A vonal az osztályátlag, a zöld sáv a te előnyöd." : lost ? "A vonal az osztályátlag, a szürke sáv az ő előnye." : "A vonal az osztályátlag."
        return cut ? says + " A legnagyobb különbségek:" : says
    }

    /// The class average's line runs through all the rows; the bar grows out of it.
    private func bar(_ lead: Double, line: Double, span: Double, after: Double) -> some View {
        GeometryReader { geo in
            let room = geo.size.width - 3, x = room * line, length = span > 0 ? room * abs(lead) / span : 0
            Rectangle().fill(RecapLook.fg).frame(width: 3)
                .offset(x: x)
            UnevenRoundedRectangle(cornerRadii: lead > 0 ? .init(bottomTrailing: 5, topTrailing: 5) : .init(topLeading: 5, bottomLeading: 5), style: .continuous)
                .fill(lead > 0 ? Color.grade(5) : RecapLook.dim).environment(\.colorScheme, lead > 0 ? .light : scheme)
                .frame(width: length, height: min(geo.size.height * 0.56, 20))
                .scaleEffect(x: on ? 1 : 0, anchor: lead > 0 ? .leading : .trailing)
                .enters(on, after: after, .easeOut(duration: 0.7))
                .frame(height: geo.size.height)
                .offset(x: lead > 0 ? x + 3 : x - length)
        }
    }

    private func value(_ lead: Double) -> some View {
        Text(lead > 0 ? "+\(lead.hu2)" : lead < 0 ? "−\(abs(lead).hu2)" : "0,00").font(.recap(small ? .footnote : .subheadline)).monospacedDigit()
            .foregroundStyle(lead > 0 ? RecapLook.fg : RecapLook.soft)
    }
}
