import SwiftUI

/// The first name and the school year, over a row of the grades it is about.
struct RecapIntroPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        let name = recap.firstName
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: "Szia\(name.isEmpty ? "" : ", \(name)")! Ez volt a tanéved: \(recap.schoolYear).", line: RecapCopy.line(.intro, recap), on: on, after: 1.4) {
                if !name.isEmpty { Text("Szia,").font(.recapTitle) }
                Text(name.isEmpty ? "Szia!" : name).font(.recapHero(136)).lineLimit(1).minimumScaleFactor(0.2)
                    .offset(x: on ? 0 : -500).enters(on, after: 0.1)
                Text("Ez volt a tanéved:").font(.recapTitle).opacity(on ? 1 : 0).enters(on, after: 0.5)
                Text(recap.schoolYear).font(.recapHero(96)).foregroundStyle(Plakat.yellow).lineLimit(1).minimumScaleFactor(0.5)
                    .offset(x: on ? 0 : -500).enters(on, after: 0.5)
                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { n in
                        RecapGradeTile(grade: n, size: 34).frame(minHeight: 48, idealHeight: 48, maxHeight: 72)
                            .opacity(on ? 1 : 0).offset(y: on ? 0 : 40).enters(on, after: 0.8 + 0.07 * Double(n))
                    }
                }
                .padding(.top, 12)
            }
        }
    }
}
