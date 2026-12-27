import SwiftUI

/// A hand of grades is dealt under the greeting.
struct RecapIntroPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.intro, recap), on: on) {
                GeometryReader { room in
                    let height = min(room.size.height * 0.66, 184), width = height * 0.72
                    ZStack {
                        ForEach(1...5, id: \.self) { n in
                            card(n, height).frame(width: width, height: height)
                                .rotationEffect(.degrees(on ? Double(n - 3) * 13 : 0), anchor: UnitPoint(x: 0.5, y: 1.5))
                                .enters(on, after: 0.5 + 0.06 * Double(n), .spring(duration: 0.7, bounce: 0.2))
                        }
                    }
                    .offset(y: on ? 0 : 120).opacity(on ? 1 : 0).enters(on, after: 0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minHeight: 200, idealHeight: 230, maxHeight: 320)
            }
        }
    }

    private func card(_ n: Int, _ height: CGFloat) -> some View {
        let number = Text("\(n)").font(.recap(height * 0.22)).foregroundStyle(Color.onGrade(n)).padding(height * 0.07)
        return RoundedRectangle(cornerRadius: height * 0.12, style: .continuous).fill(Color.grade(n))
            .overlay(alignment: .topLeading) { number }
            .overlay(alignment: .bottomTrailing) { number.rotationEffect(.degrees(180)) }
            .environment(\.colorScheme, .light)
            .shadow(color: .black.opacity(0.14), radius: 9, y: 5)
    }
}
