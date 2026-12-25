import SwiftUI

/// The year's grades counted up, and ticked off on the wall in fives.
struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        let n = recap.gradeCount, line = RecapCopy.line(.numbers, recap)
        let extras = Self.extras(homework: recap.homeworkCount, tests: recap.testCount)
        // by its digits, not by shrinking: the number would jump at 10 and at 100 on its way up
        let size: CGFloat = n < 100 ? 210 : n < 1000 ? 166 : 124
        RecapStage(motion: motion) { on in
            RecapSheet {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Idén").font(.recapTitle)
                    RecapCounter(value: Double(n), on: on)
                        .font(.system(size: size, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.3)
                        .padding(.vertical, -size * 0.1)
                    Text("jegyet kaptál.").font(.recapTitle)
                    if let extras {
                        Text("Mellé \(extras) jutott.").font(.recapBody).padding(.top, 8)
                            .opacity(on ? 1 : 0).enters(on, after: 1.3, .easeOut(duration: 0.4))
                    }
                    if n > 0 {
                        RecapTally(count: n, drawn: on ? Double(n) : 0).animation(on ? .easeOut(duration: 1.4) : nil, value: on)
                            .frame(minHeight: 100, idealHeight: 120, maxHeight: n < 100 ? 120 : 230).padding(.vertical, 24)
                    }
                    RecapPunchline(text: line, on: on, after: 1.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Idén \(n) jegyet kaptál.\(extras.map { " Mellé \($0) jutott." } ?? "") \(line)")
            }
        }
    }

    /// "87 házi feladat és 41 bejelentett dolgozat", without what there was none of.
    static func extras(homework: Int, tests: Int) -> String? {
        let parts = [homework > 0 ? "\(homework) házi feladat" : nil, tests > 0 ? "\(tests) bejelentett dolgozat" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " és ")
    }
}

/// Tally marks: four strokes and one across them.
private struct RecapTally: View, Animatable {
    let count: Int
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let grid = RecapGrid((count + 4) / 5, in: size, largest: 58)
            var path = Path()
            for i in 0..<min(count, Int(drawn)) {
                let group = i / 5, stroke = i % 5, side = grid.side
                let x = Double(group % grid.columns) * side, y = Double(group / grid.columns) * side
                if stroke < 4 {
                    let at = x + side * (0.14 + 0.17 * Double(stroke)), lean = side * 0.02 * Double((i * 7) % 3 - 1)  // by hand
                    path.move(to: CGPoint(x: at + lean, y: y + side * 0.14))
                    path.addLine(to: CGPoint(x: at - lean, y: y + side * 0.8))
                } else {
                    path.move(to: CGPoint(x: x + side * 0.03, y: y + side * 0.66))
                    path.addLine(to: CGPoint(x: x + side * 0.78, y: y + side * 0.26))
                }
            }
            context.stroke(path, with: .color(Color(hex: 0xD9F99D)), style: StrokeStyle(lineWidth: max(1.5, grid.side * 0.085), lineCap: .round))
        }
    }
}
