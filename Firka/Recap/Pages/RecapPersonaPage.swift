import SwiftUI

/// A card face down; a tap turns it and shows what kind of student the year was.
struct RecapPersonaPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void
    @State private var turned = false
    /// A second tap of an excited finger is still the card's; later ones turn the page.
    @State private var settled = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var flipped: Bool { turned || motion == .still }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.persona, recap), on: on, whole: false) {
                RecapFinaleFlip(turn: flipped ? 1 : 0, front: front, back: back)
                    .frame(minHeight: 310, idealHeight: 330, maxHeight: typeSize.isAccessibilitySize ? nil : 400)
                    // a nudge after a while: it can be touched
                    .keyframeAnimator(initialValue: 0.0, trigger: on) { $0.rotationEffect(.degrees($1)) } keyframes: { _ in
                        LinearKeyframe(0, duration: 2.4)
                        CubicKeyframe(3, duration: 0.12)
                        CubicKeyframe(-3, duration: 0.18)
                        CubicKeyframe(2, duration: 0.16)
                        CubicKeyframe(0, duration: 0.2)
                    }
                    .rises(on, after: 0.6)
                    .contentShape(.rect(cornerRadius: 28))
                    .gesture(TapGesture().onEnded(flip), including: settled || motion == .still ? .subviews : .all)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.spoken(recap, flipped: flipped))
                    .accessibilityAddTraits(flipped ? [] : .isButton)
                    .accessibilityAction { flip() }
                    .accessibilityIdentifier("recapPersonaCard")
            }
        }
        .task(id: turned) {
            guard turned else { return }
            try? await Task.sleep(for: .seconds(1))
            settled = true
        }
    }

    private var front: some View {
        let p = recap.persona
        return RecapFinaleFace(emoji: p.emoji, name: p.name, text: p.text, small: true)
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).modifier(RecapCardGround())
    }

    /// The same for everyone.
    private var back: some View {
        VStack(spacing: 14) {
            Text("?").font(.recap(120))
            Label("Koppints a kártyára!", systemImage: "hand.tap.fill").font(.system(.headline, weight: .semibold)).foregroundStyle(RecapLook.soft)
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).modifier(RecapCardGround())
    }

    private func flip() {
        guard !turned, motion == .playing else { return }
        withAnimation(.spring(duration: 0.8, bounce: 0.25)) { turned = true }
        RevealFeel.success.play()
        answered()
        AccessibilityNotification.Announcement(Self.spoken(recap, flipped: true)).post()
    }

    /// Before the flip not a word of what is on the other side.
    static func spoken(_ r: YearRecap, flipped: Bool) -> String {
        flipped ? "\(r.persona.name). \(r.persona.text)" : "Koppints a kártyára, és megfordul."
    }
}

/// Two faces of one card: from 0 to 1 it turns around, the other one up from halfway. The front isn't there before, not even
/// unseen; room for one is kept by blank lines, so the page doesn't rearrange itself halfway.
private struct RecapFinaleFlip<Front: View, Back: View>: View, Animatable {
    nonisolated var turn: Double
    let front: Front
    let back: Back
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }

    var body: some View {
        ZStack {
            RecapFinaleFace(emoji: " ", name: " ", text: " \n \n ", small: true).padding(20).hidden()
            if turn < 0.5 { back.transition(.identity) } else { front.transition(.identity) }
        }
        .rotation3DEffect(.degrees(turn < 0.5 ? turn * 180 : turn * 180 - 180), axis: (0, 1, 0), perspective: 0.5)
    }
}
