import SwiftUI

/// The hardest subject. The better its average, the meeker the face.
struct RecapNemesisPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.nemesis, recap), on: on) {
                if let n = recap.nemesis {
                    VStack(spacing: 14) {
                        Text(Self.face(n.average)).font(.system(size: 128)).scaleEffect(on ? 1 : 0.5).rises(on, after: 0.6)
                        RecapPill(text: n.average.hu2, grade: Rounding().grade(n.average), size: 32).rises(on, after: 0.9)
                    }
                }
            }
        }
    }

    /// The bands the page's jokes have (RecapCopy).
    static func face(_ average: Double) -> String { average.hundredths >= 450 ? "🐹" : average.hundredths >= 350 ? "😼" : "👹" }
}
