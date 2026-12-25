import SwiftUI

/// A card face down; a tap turns it and shows what kind of student the year was.
struct RecapPersonaPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void
    @State private var turned = false
    /// The confetti falls since then.
    @State private var burst: Date?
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
        .overlay {
            if let burst, motion == .playing {
                TimelineView(.animation) { RecapFinaleConfetti(seconds: $0.date.timeIntervalSince(burst)) }
                    .allowsHitTesting(false)
            }
        }
        .task(id: turned) {
            guard turned else { return }
            try? await Task.sleep(for: .seconds(1))
            settled = true
            try? await Task.sleep(for: .seconds(RecapFinaleConfetti.length - 1))
            burst = nil
        }
    }

    private func sheet(_ on: Bool, small: Bool) -> some View {
        VStack(spacing: small ? 12 : 18) {
            Text(flipped ? "Ilyen diák voltál" : "Milyen diák voltál?").font(.recapTitle).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .accessibilityHidden(true)
            RecapFinaleFlip(turn: flipped ? 1 : 0, front: front(small), back: back(small), small: small)
                .frame(maxWidth: 340, minHeight: 280, maxHeight: typeSize.isAccessibilitySize ? nil : 470)
                // a nudge after a while: it can be touched
                .keyframeAnimator(initialValue: 0.0, trigger: on) { $0.rotationEffect(.degrees($1)) } keyframes: { _ in
                    LinearKeyframe(0, duration: 1.6)
                    CubicKeyframe(4, duration: 0.12)
                    CubicKeyframe(-4, duration: 0.18)
                    CubicKeyframe(3, duration: 0.16)
                    CubicKeyframe(0, duration: 0.2)
                }
                .rotationEffect(.degrees(on ? 0 : 25)).offset(y: on ? 0 : 700).recapFinale(on, after: 0.1, .spring(duration: 0.8, bounce: 0.3))
                .contentShape(.rect(cornerRadius: 32))
                .gesture(TapGesture().onEnded(flip), including: settled || motion == .still ? .subviews : .all)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.spoken(recap, flipped: flipped))
                .accessibilityAddTraits(flipped ? [] : .isButton)
                .accessibilityAction { flip() }
                .accessibilityIdentifier("recapPersonaCard")
            Text(RecapCopy.line(.persona, recap)).font(.recapBody).fixedSize(horizontal: false, vertical: true)
                .opacity(on ? 1 : 0).recapFinale(on, after: 0.8, .easeOut(duration: 0.4))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word is wider than the phone
    }

    private func front(_ small: Bool) -> some View {
        let p = recap.persona
        return RecapFinaleFace(emoji: p.emoji, name: p.name, text: p.text, small: small)
            .modifier(RecapFinaleCardShape(gradient: p.gradient))
    }

    /// The same for everyone.
    private func back(_ small: Bool) -> some View {
        VStack(spacing: small ? 4 : 16) {
            Text("?").font(.system(size: small ? 130 : 170, weight: .black, design: .rounded)).foregroundStyle(Color(hex: 0x7C2D12))
            let hint = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            hint {
                Image(systemName: "hand.tap.fill")
                Text("Koppints a kártyára!")
            }
            .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(Color(hex: 0x7C2D12), in: .rect(cornerRadius: 26))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color(hex: 0xFDE047)
            RecapFinaleRays().fill(Color(hex: 0xFACC15))
        }
        .modifier(RecapFinaleCardShape(gradient: .gold))
    }

    private func flip() {
        guard !turned, motion == .playing else { return }
        withAnimation(.spring(duration: 0.8, bounce: 0.25)) { turned = true }
        burst = .now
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
            RecapFinaleFace(emoji: " ", name: " \n ", text: " \n \n \n ", small: small).padding(8).hidden()
            if turn < 0.5 { back.transition(.identity) } else { front.transition(.identity) }
        }
        .rotation3DEffect(.degrees(turn < 0.5 ? turn * 180 : turn * 180 - 180), axis: (0, 1, 0), perspective: 0.5)
    }
}
