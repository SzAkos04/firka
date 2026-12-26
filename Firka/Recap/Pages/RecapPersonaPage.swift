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
            if typeSize.isAccessibilitySize {
                ScrollView { sheet(on, small: false) }
            } else {
                ViewThatFits(in: .vertical) {
                    sheet(on, small: false)
                    sheet(on, small: true)
                    ScrollView { sheet(on, small: true) }
                }
            }
        }
        .task(id: turned) {
            guard turned else { return }
            try? await Task.sleep(for: .seconds(1))
            settled = true
        }
    }

    private func sheet(_ on: Bool, small: Bool) -> some View {
        VStack(spacing: small ? 12 : 18) {
            Text(flipped ? "Ilyen diák voltál" : "Milyen diák voltál?").font(.recapTitle).frame(maxWidth: .infinity, alignment: .leading).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .accessibilityHidden(true)
            RecapFinaleFlip(turn: flipped ? 1 : 0, front: front(small), back: back(small), small: small)
                .frame(minHeight: 280, maxHeight: typeSize.isAccessibilitySize ? nil : 470)
                // a nudge after a while: it can be touched
                .keyframeAnimator(initialValue: 0.0, trigger: on) { $0.rotationEffect(.degrees($1)) } keyframes: { _ in
                    LinearKeyframe(0, duration: 1.6)
                    CubicKeyframe(4, duration: 0.12)
                    CubicKeyframe(-4, duration: 0.18)
                    CubicKeyframe(3, duration: 0.16)
                    CubicKeyframe(0, duration: 0.2)
                }
                .offset(y: on ? 0 : 700).enters(on, after: 0.1)
                .contentShape(.rect(cornerRadius: 16))
                .gesture(TapGesture().onEnded(flip), including: settled || motion == .still ? .subviews : .all)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.spoken(recap, flipped: flipped))
                .accessibilityAddTraits(flipped ? [] : .isButton)
                .accessibilityAction { flip() }
                .accessibilityIdentifier("recapPersonaCard")
            RecapPunchline(text: RecapCopy.line(.persona, recap), on: on, after: 0.8).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word is wider than the phone
    }

    private func front(_ small: Bool) -> some View {
        let p = recap.persona
        return RecapFinaleFace(emoji: p.emoji, name: p.name, text: p.text, small: small).padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(p.color.fill, in: .rect(cornerRadius: 16))
    }

    /// The same for everyone.
    private func back(_ small: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("?").font(.recapHero(small ? 180 : 260)).padding(.vertical, -20)
            Spacer(minLength: 0)
            let hint = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            hint {
                Image(systemName: "hand.tap.fill")
                Text("Koppints a kártyára!")
            }
            .font(.recapBody)
        }
        .foregroundStyle(Plakat.onYellow)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Plakat.yellow, in: .rect(cornerRadius: 16))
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
        (flipped ? "Ilyen diák voltál: \(r.persona.name). \(r.persona.text)" : "Milyen diák voltál? Koppints a kártyára, és megfordul.")
            + " " + RecapCopy.line(.persona, r)
    }
}

/// Two faces of one card: from 0 to 1 it turns around, the other one up from halfway. The front isn't there before, not even
/// unseen; room for one is kept by blank lines, so the page doesn't rearrange itself halfway.
private struct RecapFinaleFlip<Front: View, Back: View>: View, Animatable {
    nonisolated var turn: Double
    let front: Front
    let back: Back
    let small: Bool
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }

    var body: some View {
        ZStack {
            RecapFinaleFace(emoji: " ", name: " \n ", text: " \n \n \n ", small: small).padding(20).hidden()
            if turn < 0.5 { back.transition(.identity) } else { front.transition(.identity) }
        }
        .rotation3DEffect(.degrees(turn < 0.5 ? turn * 180 : turn * 180 - 180), axis: (0, 1, 0), perspective: 0.5)
    }
}
