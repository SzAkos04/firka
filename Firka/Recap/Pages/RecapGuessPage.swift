import SwiftUI

/// Which grade was given most often: the student taps one, then the five race upwards and the page comments on the guess.
struct RecapGuessPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void
    /// The grade tapped.
    @State var guess: Int?

    var body: some View {
        let modes = recap.modes, question = "Melyik jegyből kaptad a legtöbbet?"
        RecapStage(motion: motion) { on in
            // its own stage: the answer's texts are put in place first, then move
            RecapStage(motion: guess == nil ? .waiting : motion) { done in
                RecapSheet {
                    VStack(spacing: 12) {
                        // both texts keep their room, so nothing jumps at the tap
                        ZStack {
                            Text(question).font(.recapTitle).fixedSize(horizontal: false, vertical: true)
                                .opacity(done ? 0 : 1).enters(done, after: 0, .easeOut(duration: 0.2))
                            // the answer isn't on the page at all before the tap, not even unseen
                            Text(guess != nil ? Self.verdict(modes) : " ").font(.system(size: 76, weight: .black, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.3)
                                .opacity(done ? 1 : 0).scaleEffect(done ? 1 : 0.4).enters(done, after: 1.5)
                                .accessibilityHidden(true)
                        }
                        ZStack {
                            Text("?").font(.system(size: 210, weight: .black, design: .rounded))
                                .rotationEffect(.degrees(on ? 8 : -60)).scaleEffect(on && !done ? 1 : 0.2)
                                .enters(on, after: 0.1).opacity(done ? 0 : 1).enters(done, after: 0, .easeIn(duration: 0.2))
                                .accessibilityHidden(true)
                            RecapRace(counts: recap.counts, reached: done ? Double(recap.counts.max() ?? 0) : 0)
                                .animation(done ? .easeInOut(duration: 1.4).delay(0.2) : nil, value: done)
                                .opacity(done ? 1 : 0)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 180, idealHeight: 200, maxHeight: 380)
                        HStack(alignment: .top, spacing: RecapRace.gap) {
                            ForEach(1...5, id: \.self) { n in button(n, on) }
                        }
                        ZStack(alignment: .top) {
                            RecapPunchline(text: RecapCopy.line(.guess, recap), on: on, after: 0.9)
                                .opacity(done ? 0 : 1).enters(done, after: 0, .easeOut(duration: 0.2))
                            RecapPunchline(text: guess.map { RecapCopy.guessed($0, recap) } ?? " ", on: done, after: 1.9).accessibilityHidden(true)
                        }
                    }
                    .accessibilityElement(children: guess != nil ? .ignore : .contain)
                    .accessibilityLabel(guess.map(result) ?? "")
                }
            }
        }
        .sensoryFeedback(.impact, trigger: guess)
    }

    private func button(_ n: Int, _ on: Bool) -> some View {
        Button { choose(n) } label: {
            VStack(spacing: 4) {
                RecapGradeTile(grade: n, size: 44).frame(height: 88)
                    .overlay { if guess == n { RoundedRectangle(cornerRadius: 44 / 3).strokeBorder(.white, lineWidth: 4) } }
                Text(guess == n ? "tipped" : " ").font(.system(size: 15, weight: .heavy, design: .rounded))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(guess == nil)  // afterwards a tap here turns the page, as anywhere
        .accessibilityLabel(Self.names[n - 1].capitalizedFirst)
        .accessibilityIdentifier("recapGuess\(n)")
        .offset(y: on ? 0 : 260).opacity(on ? 1 : 0).enters(on, after: 0.25 + 0.08 * Double(n))
    }

    private func choose(_ n: Int) {
        guard guess == nil else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = motion == .still
        withTransaction(transaction) { guess = n }
        answered()
        // not `accessibilityFocused`: with it ImageRenderer draws nothing of the page
        AccessibilityNotification.Announcement(result(n)).post()
    }

    private func result(_ n: Int) -> String { "\(Self.spoken(recap.counts, recap.modes)) \(RecapCopy.guessed(n, recap))" }

    private static let names = ["egyes", "kettes", "hármas", "négyes", "ötös"]

    /// Each grade's part of the most frequent one.
    static func shares(_ counts: [Int]) -> [Double] { counts.map { Double($0) / Double(max(counts.max() ?? 0, 1)) } }

    static func verdict(_ modes: [Int]) -> String {
        modes.count > 2 ? "Holtverseny!" : modes.map { names[$0 - 1] }.joined(separator: " és ").capitalizedFirst + "!"
    }

    static func spoken(_ counts: [Int], _ modes: [Int]) -> String {
        "\(verdict(modes)) \(zip(counts, names).map { "\($0) \($1)" }.joined(separator: ", "))."
    }
}

/// Five bars growing at one speed, each stopping at its own count: the last one still going has won.
private struct RecapRace: View, Animatable {
    static let gap: CGFloat = 8
    let counts: [Int]
    nonisolated var reached: Double
    nonisolated var animatableData: Double { get { reached } set { reached = newValue } }

    var body: some View {
        let most = counts.max() ?? 0, over = most > 0 && reached >= Double(most)
        GeometryReader { room in
            HStack(alignment: .bottom, spacing: Self.gap) {
                ForEach(Array(zip(counts, RecapGuessPage.shares(counts)).enumerated()), id: \.offset) { i, bar in
                    let won = over && bar.0 == most
                    let share = most == 0 ? 0 : min(bar.1, reached / Double(most))
                    VStack(spacing: 2) {
                        Image(systemName: "crown.fill").font(.system(size: 26)).foregroundStyle(Color(hex: 0xFDE047))
                            .opacity(won ? 1 : 0)
                        Text("\(min(bar.0, Int(reached)))").font(.system(size: 26, weight: .black, design: .rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                        UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 14)
                            .fill(won ? AnyShapeStyle(.white) : AnyShapeStyle(Color.grade(i + 1)))
                            .environment(\.colorScheme, .light)
                            .frame(height: max(0, room.size.height - 66) * share)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
