import SwiftUI

/// The first name and the school year fly in under a hand of grades.
struct RecapIntroPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        let name = recap.firstName, line = RecapCopy.line(.intro, recap)
        RecapStage(motion: motion) { on in
            RecapSheet {
                VStack(spacing: 0) {
                    cards(on)
                    if !name.isEmpty {
                        Text("Szia,").font(.recapTitle).padding(.top, 28).opacity(on ? 1 : 0).enters(on, after: 0.35)
                    }
                    Text(name.isEmpty ? "Szia!" : name).font(.recapHero).lineLimit(1).minimumScaleFactor(0.2)
                        .offset(x: on ? 0 : -500).enters(on, after: 0.35)
                    Text(recap.schoolYear).font(.system(size: 52, weight: .black, design: .rounded)).foregroundStyle(Color(hex: 0x1E1B4B))
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .padding(.horizontal, 22).padding(.vertical, 6)
                        .background(Color(hex: 0xF9A8D4), in: .rect(cornerRadius: 18))
                        .rotationEffect(.degrees(on ? -5 : 25)).offset(x: on ? 0 : 500).enters(on, after: 0.75)
                        .padding(.top, 8)
                    RecapPunchline(text: line, on: on, after: 1.5).padding(.top, 44)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Szia\(name.isEmpty ? "" : ", \(name)")! Ez volt a tanéved: \(recap.schoolYear). \(line)")
            }
        }
    }

    /// 1 to 5, dealt from one pile.
    private func cards(_ on: Bool) -> some View {
        ZStack {
            ForEach(1...5, id: \.self) { n in
                RecapGradeTile(grade: n, size: 40, corner: .topLeading).frame(width: 84, height: 116)
                    .shadow(color: .black.opacity(0.25), radius: 4, x: -2)
                    .rotationEffect(.degrees(on ? Double(n - 3) * 18 : 0), anchor: UnitPoint(x: 0.5, y: 1.5))
            }
        }
        .scaleEffect(on ? 1 : 0.2).offset(y: on ? 0 : -300).enters(on, after: 0)
        .frame(height: 150, alignment: .top)
    }
}

// What only the pages intro, numbers, guess, top, streak and rhythm share.

/// The page's content in the middle of the screen; it scrolls only when it doesn't fit, as ImageRenderer draws no ScrollView.
struct RecapSheet<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            sheet
            ScrollView { sheet }
        }
    }
    private var sheet: some View {
        content.padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word ("következetes") is wider than the phone
    }
}

/// The page's joke, after everything else has landed.
struct RecapPunchline: View {
    let text: String
    let on: Bool
    let after: Double

    var body: some View {
        Text(text).font(.recapBody).fixedSize(horizontal: false, vertical: true)
            .opacity(on ? 1 : 0).offset(y: on ? 0 : 14).enters(on, after: after, .easeOut(duration: 0.4))
    }
}

extension View {
    /// Moves to its place `after` seconds once `on`; back at once.
    func enters(_ on: Bool, after: Double, _ animation: Animation = .spring(duration: 0.6, bounce: 0.35)) -> some View {
        self.animation(on ? animation.delay(after) : nil, value: on)
    }
}

/// A grade on its own light colour, whichever mode the phone is in; as large as its frame, the number in the middle or a `corner`.
struct RecapGradeTile: View {
    let grade: Int
    let size: CGFloat
    var corner = Alignment.center

    var body: some View {
        RoundedRectangle(cornerRadius: size / 3).fill(Color.grade(grade))
            .overlay(alignment: corner) {
                Text("\(grade)").font(.system(size: size, weight: .black, design: .rounded)).foregroundStyle(Color.onGrade(grade))
                    .padding(corner == .center ? 0 : size / 5)
            }
            .environment(\.colorScheme, .light)
    }
}

/// `count` equal squares in rows, as large as `room` allows.
struct RecapGrid: Equatable {
    let columns: Int
    let side: Double

    init(columns: Int, side: Double) { (self.columns, self.side) = (columns, side) }
    init(_ count: Int, in room: CGSize, largest: Double) {
        var best = RecapGrid(columns: 1, side: 0)
        for columns in 1...max(count, 1) {
            let rows = (count + columns - 1) / columns
            let side = min(largest, room.width / Double(columns), room.height / Double(max(rows, 1)))
            if side >= best.side, side > 0 { best = RecapGrid(columns: columns, side: side) }  // as large: the longer rows
        }
        self = best
    }
}
