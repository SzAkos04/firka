import SwiftUI

/// Which grade was given most often: the student taps one, and the five tiles themselves grow into the year's bars, the
/// guessed one marked.
struct RecapGuessPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void
    /// The grade tapped.
    @Binding var guess: Int?
    /// The tiles have started to grow.
    @State private var grown = false
    /// Tapped just now, not on an earlier visit.
    @State private var fresh = false

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.guess, recap, guess: guess), on: on, whole: guess != nil, pictured: RecapCopy.pictured(.guess, recap), changes: motion) {
                RecapGuessTiles(counts: recap.counts, modes: recap.modes, guess: guess, on: on, choose: choose, grown: guess != nil && (grown || motion == .still) ? 1 : 0)
                    .frame(minHeight: 210, idealHeight: 270, maxHeight: .infinity)  // at the page's foot, whatever the words above need
            }
        }
        .task(id: guess) {
            guard let guess, motion == .playing else { return }
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.2)) { grown = true }
            try? await Task.sleep(for: .seconds(1.2))
            if fresh, !Task.isCancelled, recap.modes.contains(guess) { RevealFeel.success.play() }
        }
    }

    private func choose(_ n: Int) {
        guard guess == nil else { return }
        fresh = true
        withAnimation(motion == .still ? nil : .snappy(duration: 0.35)) { guess = n }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        answered()
        // not `accessibilityFocused`: with it ImageRenderer draws nothing of the page
        AccessibilityNotification.Announcement(RecapCopy.story(.guess, recap, guess: n).spoken).post()
    }
}

/// The five grades: tiles to tap at `grown` 0, bars as high as their counts at 1, and every step between.
private struct RecapGuessTiles: View, Animatable {
    let counts: [Int]
    /// The grades given most often.
    let modes: [Int]
    let guess: Int?
    let on: Bool
    let choose: (Int) -> Void
    nonisolated var grown: Double
    nonisolated var animatableData: Double { get { grown } set { grown = newValue } }

    var body: some View {
        let most = Double(max(counts.max() ?? 0, 1))
        GeometryReader { room in
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(1...5, id: \.self) { n in
                    let count = counts[n - 1], bar = 50 + (min(room.size.height, 380) - 50 - 64) * Double(count) / most
                    VStack(spacing: 7) {
                        Text("\(Int((Double(count) * grown).rounded()))").font(.recap(20)).lineLimit(1).minimumScaleFactor(0.5).opacity(min(grown * 4, 1))
                        tile(n, height: 84 + (bar - 84) * grown)
                        Text("a tipped").font(.system(size: 14, weight: .semibold)).foregroundStyle(RecapLook.soft).lineLimit(1).minimumScaleFactor(0.6)
                            .opacity(guess == n ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                    .rises(on, after: 0.5 + 0.07 * Double(n))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func tile(_ n: Int, height: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { choose(n) } label: {
            shape.fill(Color.grade(n))
                .overlay(alignment: .bottom) { Text("\(n)").font(.recap(32)).foregroundStyle(Color.onGrade(n)).padding(.bottom, 23 - 17 * grown) }
                .environment(\.colorScheme, .light)
                // what is neither the answer nor the guess steps back
                .opacity(modes.contains(n) || guess == n ? 1 : 1 - 0.5 * grown)
                .overlay { if guess == n { shape.strokeBorder(RecapLook.fg, lineWidth: 3.5) } }
                .frame(height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(guess == nil)  // afterwards a tap here turns the page, as anywhere
        .accessibilityLabel(["Egyes", "Kettes", "Hármas", "Négyes", "Ötös"][n - 1])
        .accessibilityIdentifier("recapGuess\(n)")
    }
}
