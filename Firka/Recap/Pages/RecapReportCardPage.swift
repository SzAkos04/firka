import SwiftUI

/// The final grades drop onto the report card one by one; the average is stamped on it.
struct RecapReportCardPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let ink = Color(hex: 0x3B0A2A)

    var body: some View {
        RecapStage(motion: motion) { on in
            ViewThatFits(in: .vertical) {
                sheet(on, roomy: true)
                if !typeSize.isAccessibilitySize { sheet(on, roomy: false) }
                ScrollView { sheet(on, roomy: true) }
            }
        }
    }

    private func sheet(_ on: Bool, roomy: Bool) -> some View {
        let card = recap.reportCard, end = Self.delay(card.count, of: card.count)
        return VStack(spacing: roomy ? 18 : 10) {
            VStack(spacing: roomy ? 6 : 2) {
                head(on, after: end)
                ForEach(Array(card.enumerated()), id: \.offset) { i, final in
                    VStack(spacing: roomy ? 6 : 2) {
                        Rectangle().fill(Self.ink.opacity(0.15)).frame(height: 1)
                        row(final, roomy: roomy)
                    }
                    .rotationEffect(.degrees(on ? 0 : i.isMultiple(of: 2) ? 9 : -9)).offset(y: on ? 0 : -260).opacity(on ? 1 : 0)
                    .recapFinale(on, after: Self.delay(i, of: card.count))
                }
                if card.contains(where: { Self.step($0) != 0 }) {
                    Text("Nyíl: változás a félévhez képest").font(.system(.caption, design: .rounded, weight: .semibold))
                }
            }
            .foregroundStyle(Self.ink)
            .padding(.horizontal, 16).padding(.vertical, roomy ? 12 : 8)
            .background(Color(hex: 0xFFFBEB), in: .rect(cornerRadius: 22))
            Text(RecapCopy.line(.reportCard, recap)).font(.recapBody).fixedSize(horizontal: false, vertical: true)
                .opacity(on ? 1 : 0).recapFinale(on, after: end + 0.55, .easeOut(duration: 0.4))
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word is wider than the phone
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(recap))
    }

    private func head(_ on: Bool, after: Double) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: large ? .center : .leading, spacing: 0) {
                Text("Bizonyítvány").font(.system(.title, design: .rounded, weight: .black)).lineLimit(1).minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                Text(recap.schoolYear).font(.system(.subheadline, design: .rounded, weight: .bold))
            }
            .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
            if let average = recap.reportAverage {
                VStack(spacing: -2) {
                    Text(average.hu2).font(.system(size: large ? 52 : 30, weight: .black, design: .rounded)).monospacedDigit()
                    Text("átlag").font(.system(size: large ? 28 : 13, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(RecapPage.reportCard.gradient.fill, in: .rect(cornerRadius: 14))
                .rotationEffect(.degrees(on ? 6 : -30)).scaleEffect(on ? 1 : 3).opacity(on ? 1 : 0)
                .recapFinale(on, after: after, .spring(duration: 0.4, bounce: 0.35))
            }
        }
        .zIndex(1)
    }

    @ViewBuilder private func row(_ f: YearRecap.Final, roomy: Bool) -> some View {
        let large = typeSize.isAccessibilitySize
        let name = Text(f.subject.name).font(.system(roomy ? .headline : .subheadline, design: .rounded, weight: .bold))
            .lineLimit(large ? nil : roomy ? 2 : 1).minimumScaleFactor(large ? 1 : 0.5)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(large ? .center : .leading)
        let grade = HStack(spacing: 6) {
            if Self.step(f) != 0 {
                Image(systemName: Self.step(f) > 0 ? "arrow.up" : "arrow.down").font(.system(size: large ? 26 : roomy ? 13 : 11, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: large ? 44 : roomy ? 22 : 18, height: large ? 44 : roomy ? 22 : 18)
                    .background(Color(hex: Self.step(f) > 0 ? 0x166534 : 0xB91C1C), in: .circle)
            }
            RecapFinaleGrade(shown: f.shown, level: f.level, size: large ? 48 : roomy ? 30 : 22)
        }
        // a teacher's own sentences go under the subject, whole
        if f.level == nil, large || f.shown.count > 24 {
            VStack(alignment: large ? .center : .leading, spacing: 2) {
                name
                Text(f.shown).font(.system(.subheadline, design: .rounded, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(large ? .center : .leading)
            }
            .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
        } else if large {
            VStack(spacing: 4) { name; grade }
        } else {
            HStack(spacing: 8) { name.frame(maxWidth: .infinity, alignment: .leading); grade }
        }
    }

    /// 1 up, −1 down against the half-year grade; 0: unchanged, or nothing to compare.
    static func step(_ f: YearRecap.Final) -> Int {
        guard let level = f.level, let half = f.half else { return 0 }
        return (level - half).signum()
    }

    /// When a subject lands; `i` = `count`: the average.
    static func delay(_ i: Int, of count: Int) -> Double { 0.35 + Double(i) * min(0.16, 1.6 / Double(max(count, 1))) }

    static func spoken(_ r: YearRecap) -> String {
        let grades = r.reportCard.map { f in
            "\(f.subject.name): \(f.shown)" + (step(f) == 0 ? "" : ", félévkor \(f.half!)") + (f.shown.hasSuffix(".") ? "" : ".")
        }
        let average = r.reportAverage.map { ["Az átlaga \($0.hu2)."] } ?? []
        return (["Bizonyítvány."] + grades + average + [RecapCopy.line(.reportCard, r)]).joined(separator: " ")
    }
}
