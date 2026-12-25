import SwiftUI

/// The week in words, one of its days bursting out of the row; under it the busiest month's calendar leaf.
struct RecapRhythmPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let r = recap.rhythm { page(r) }
    }

    private func page(_ r: YearRecap.Rhythm) -> some View {
        let line = RecapCopy.line(.rhythm, recap), days = Self.week(best: r.weekday), best = days.firstIndex(of: r.weekday) ?? 0
        return RecapStage(motion: motion) { on in
            RecapSheet {
                VStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element) { i, day in
                        if i == best {
                            band(r, on)
                        } else {
                            Text(Self.name(day).uppercased()).font(.system(days.count > 5 ? .title2 : .title, design: .rounded, weight: .black))
                                .lineLimit(1).minimumScaleFactor(0.5)
                                .opacity(on ? 1 : 0).enters(on, after: 0.1 * Double(i), .easeOut(duration: 0.25))
                                .geometryGroup()
                                .offset(y: on ? 0 : i < best ? 55 : -55).enters(on, after: 0.8)  // closed up until the band breaks in
                        }
                    }
                    month(r, on).padding(.top, 26)
                    RecapPunchline(text: line, on: on, after: 1.8).padding(.top, 22)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("A legjobb napod a \(Self.name(r.weekday)): \(r.weekdayFives) ötös. "
                    + "A legsűrűbb hónapod: \(r.month.hu("MMMM")), \(r.monthGrades) jegy. \(line)")
            }
        }
    }

    private func band(_ r: YearRecap.Rhythm, _ on: Bool) -> some View {
        VStack(spacing: -4) {
            Text(Self.name(r.weekday).uppercased()).font(.system(size: 72, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.4)
            Text("\(r.weekdayFives) ötössel a legjobb napod").font(.system(size: 21, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(Color(hex: 0x312E81))
        .padding(.horizontal, 24).padding(.vertical, 8).frame(maxWidth: .infinity)
        .background { Color(hex: 0x67E8F9).padding(.horizontal, -30) }  // past both edges, tilted too
        .padding(.horizontal, -24)
        .rotationEffect(.degrees(on ? -4 : 10)).scaleEffect(on ? 1 : 0.1).opacity(on ? 1 : 0).enters(on, after: 0.8)
        .padding(.vertical, 16)
    }

    private func month(_ r: YearRecap.Rhythm, _ on: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
        return layout {
            VStack(spacing: 0) {
                Text(r.month.hu("MMMM").uppercased()).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 6).padding(.vertical, 4).frame(maxWidth: .infinity).background(Color(hex: 0xBE123C))
                Text("\(r.monthGrades)").font(.system(size: 44, weight: .black, design: .rounded)).foregroundStyle(Color(hex: 0x312E81))
                    .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 6)
            }
            .frame(width: 104).fixedSize().background(.white).clipShape(.rect(cornerRadius: 14)).rotationEffect(.degrees(on ? 5 : -40))
            Text("jegy egyetlen hónap alatt, ez volt a csúcs").font(.recapBody).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .center : .leading)
        }
        .offset(y: on ? 0 : 60).opacity(on ? 1 : 0).enters(on, after: 1.3)
    }

    /// Weekday numbers from Monday; Saturday and Sunday only when the best day is one of them.
    static func week(best: Int) -> [Int] { [2, 3, 4, 5, 6] + ([1, 7].contains(best) ? [7, 1] : []) }
    static func name(_ weekday: Int) -> String { Calendar.hu.weekdaySymbols[weekday - 1] }
}
