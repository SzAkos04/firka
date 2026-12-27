import SwiftUI

/// The year recap as a story: bars on top, pages that move on by themselves. `RecapClock` decides; this draws it and
/// forwards touches, the app's state and what covers it.
struct RecapPlayer: View {
    let recap: YearRecap
    let close: () -> Void
    @State private var clock: RecapClock
    /// Since when the visit `visit` has been running; nil while it stands.
    @State private var since: (visit: Int, at: ContinuousClock.Instant)?
    /// The last touch down: a lift long after it was a hold, not a tap.
    @State private var pressed: ContinuousClock.Instant?
    @State private var width: CGFloat = 0
    @State private var guess: Int?
    @State private var topInset: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    /// The page's scroll view, if it has one, is at its top; `fromTop`: it was when the drag began.
    @State private var atTop = true
    @State private var fromTop: Bool?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(recap: YearRecap, start: RecapPage = .intro, close: @escaping () -> Void) {
        (self.recap, self.close) = (recap, close)
        _clock = State(initialValue: RecapClock(pages: recap.pages, start: start, autoplay: false,  // decided on appearing
                                                 times: Dictionary(uniqueKeysWithValues: recap.pages.map { ($0, RecapClock.time($0, recap)) })))
    }

    /// FIRKA_RECAP_STILL=1: no autoplay and no animation (screenshots, UI tests).
    static var still: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FIRKA_RECAP_STILL"] != nil
        #else
        false
        #endif
    }

    private var autoplays: Bool { RecapClock.autoplays(voiceOver: voiceOver, reduceMotion: reduceMotion, still: Self.still, largeText: typeSize.isAccessibilitySize) }

    var body: some View {
        let page = clock.page, still = reduceMotion || Self.still
        ZStack {
            RecapPageView(page: page, recap: recap, motion: still ? .still : .playing,
                          answered: { clock.answer() }, again: { (guess, _) = (nil, clock.again()) }, guess: $guess, known: clock.answered)
                .id(clock.visit)
                .transition(.opacity)
        }
        .animation(still ? .easeInOut(duration: 0.3) : nil, value: clock.visit)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recapPage")
        .accessibilityValue(page.rawValue)
        .onGeometryChange(for: CGSize.self) { CGSize(width: $0.size.width, height: $0.safeAreaInsets.top) }
            action: { (width, topInset) = ($0.width, $0.height) }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 1 } action: { atTop = $1 }
        // a page's own buttons win over these; VoiceOver has its own buttons instead
        .gesture(SpatialTapGesture().onEnded { tapped(x: $0.location.x) }, including: voiceOver ? .subviews : .all)
        .onLongPressGesture(minimumDuration: .infinity) {} onPressingChanged: { down in
            guard down else { return clock.resume(.held) }
            (pressed, fromTop) = (.now, nil)
            pause(.held)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 20)
            .onChanged { _ in if fromTop == nil { fromTop = atTop } }
            .onEnded { drag in
                if clock.swipe(dx: drag.translation.width, dy: drag.translation.height) {} else if RecapClock.closes(dx: drag.translation.width, dy: drag.translation.height, atTop: fromTop ?? atTop) { close() }
                fromTop = nil
            })
        // the ground again over the bars' strip and the steps': what scrolls goes under it, and they stay readable
        .overlay {
            RecapGround()
                .mask {
                    VStack(spacing: 0) {
                        Rectangle().frame(height: topInset)
                        Spacer(minLength: 0)
                        Rectangle().frame(height: autoplays ? 0 : bottomInset)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !autoplays { steps } else if page != .summary { on.opacity(clock.waiting ? 0 : 1).disabled(clock.waiting).accessibilityHidden(clock.waiting) } }
        .background { RecapGround() }
        .background { CoverWatch { $0 ? pause(.covered) : clock.resume(.covered) } }
        .statusBarHidden()
        .accessibilityAction(.escape, close)
        .task(id: [clock.visit, clock.running ? 1 : 0]) { await run() }
        .onChange(of: autoplays, initial: true) { _, on in
            bank()
            clock.autoplay = on
        }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .active { return clock.resume(.background) }
            clock.resume(.held)  // a finger lifted outside the app is never reported
            pause(.background)
        }
        .onChange(of: clock.visit) {
            atTop = true
            AccessibilityNotification.Announcement("\(clock.index + 1). oldal, összesen \(clock.pages.count)").post()
        }
    }

    /// Sleeps the rest of the page's time, once; a pause, an answer or another page cancels it.
    private func run() async {
        guard clock.running else { return since = nil }
        let left = clock.left
        since = (clock.visit, .now)
        try? await Task.sleep(for: .seconds(left))
        guard !Task.isCancelled else { return }
        since = nil
        clock.pass(left)
    }

    /// Counts the time run so far, before something stops it.
    private func bank() {
        if let since, since.visit == clock.visit { clock.pass(since.at.duration(to: .now) / .seconds(1)) }
        since = nil
    }

    private func pause(_ why: RecapClock.Pause) {
        bank()
        clock.pause(why)
    }

    private func tapped(x: CGFloat) {
        if let pressed, pressed.duration(to: .now) > .milliseconds(300) { return }
        clock.tap(x: x, width: width)
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 2) {
            // without autoplay the bars only say where the story is
            RecapBars(count: clock.pages.count, index: clock.index, progress: clock.autoplay ? clock.progress : 1,
                      seconds: clock.running ? clock.left : nil)
                .id([clock.visit, clock.running ? 1 : 0])
                .accessibilityElement()
                .accessibilityLabel("\(clock.index + 1). oldal, összesen \(clock.pages.count)")
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Bezárás")
            .accessibilityIdentifier("recapClose")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .foregroundStyle(RecapLook.fg)
    }

    /// The way on for whoever doesn't know that a tap goes on (and one on the left goes back). Its room stays while a page waits
    /// for its answer: nothing jumps when it comes.
    private var on: some View {
        Button { clock.next() } label: {
            Image(systemName: "arrow.right").font(.system(size: 20, weight: .bold)).foregroundStyle(RecapLook.onGo).frame(width: 54, height: 54).background(RecapLook.go, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Következő")
        .accessibilityIdentifier("recapOn")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 24).padding(.vertical, 6)
    }

    /// Shown when nothing moves by itself (VoiceOver, Reduce Motion): the way on that can be seen and reached.
    private var steps: some View {
        HStack {
            step("‹ Előző", id: "recapBack", off: clock.index == 0) { clock.back() }.accessibilityLabel("Előző")
            Spacer()
            step("Következő ›", id: "recapNext", off: clock.index == clock.pages.count - 1) { clock.next() }.accessibilityLabel("Következő")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func step(_ title: String, id: String, off: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).padding(.horizontal, 14).frame(minHeight: 44)
                .background(RecapLook.rail, in: Capsule())
        }
        .foregroundStyle(RecapLook.fg)
        .opacity(off ? 0.4 : 1)
        .disabled(off)
        .accessibilityIdentifier(id)
    }
}

/// One bar per page: the passed ones full, the current one filling in one linear animation over `seconds`.
private struct RecapBars: View {
    let count: Int, index: Int
    let progress: Double
    let seconds: TimeInterval?
    @State private var full = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(RecapLook.rail)
                    .overlay { Capsule().scaleEffect(x: i < index ? 1 : i > index ? 0 : full ? 1 : progress, anchor: .leading) }
            }
        }
        .frame(height: 4)
        .onAppear { if let seconds { withAnimation(.linear(duration: seconds)) { full = true } } }
    }
}

/// Tells when something lies over the player (a share sheet, an alert), which leaves the app active: UIKit dims the
/// tint of what is underneath.
private struct CoverWatch: UIViewRepresentable {
    let changed: (Bool) -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.changed = changed }

    final class Watcher: UIView {
        var changed: (Bool) -> Void = { _ in }
        override func tintColorDidChange() {
            super.tintColorDidChange()
            let covered = tintAdjustmentMode == .dimmed
            Task { @MainActor in changed(covered) }  // not from inside a view update
        }
    }
}
