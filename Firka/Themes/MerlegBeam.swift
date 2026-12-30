import SwiftUI

/// The parts every beam of Mérleg has: the ground, the support and the beam itself. In points of a drawing `width` wide.
private struct BeamPen {
    let width: Double, beam: Double, ground: Double
    static let thick = 12.0

    /// Draws the support at `x` and gives the beam's own, tipped, coordinates: y grows upwards from its upper side at 0.
    func draw(_ ctx: inout GraphicsContext, at x: Double, angle: Double, on: (inout GraphicsContext) -> Void) {
        let ink = GraphicsContext.Shading.color(Merleg.ink)
        ctx.fill(Path { $0.addLines([CGPoint(x: x, y: beam + 6), CGPoint(x: x + 38, y: ground), CGPoint(x: x - 38, y: ground)]) }, with: ink)
        ctx.fill(Path(CGRect(x: -40, y: ground, width: width + 80, height: 4)), with: ink)
        var tipped = ctx
        tipped.translateBy(x: x, y: beam)
        tipped.rotate(by: .radians(angle))
        tipped.translateBy(x: -x, y: 0)
        tipped.fill(Path(CGRect(x: 0, y: 0, width: width, height: Self.thick)), with: ink)
        on(&tipped)
    }
}

private func heavy(_ text: String, _ size: Double, _ color: Color, _ weight: Font.Weight = .black) -> Text {
    Text(text).font(.system(size: size, weight: weight)).tracking(-size * 0.055).foregroundStyle(color)
}

/// The lesson that is on: its minutes over and left, as heavy as they are many. Level at half-time.
struct MinutesBeam: View, Animatable {
    nonisolated var over: Double
    let all: Double
    nonisolated var animatableData: Double { get { over } set { over = newValue } }

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 374, left = max(all - over, 0), pen = BeamPen(width: 374, beam: 200, ground: 256)
            ctx.scaleBy(x: k, y: k)
            pen.draw(&ctx, at: 187, angle: Balance.tilt(over: over, left: left)) { ctx in
                let a = Balance.side(over, of: all), b = Balance.side(left, of: all)
                if a > 0 {
                    let box = CGRect(x: 20, y: -a, width: a, height: a)
                    ctx.stroke(Path(box.insetBy(dx: 2, dy: 2)), with: .color(Merleg.ink), lineWidth: 4)
                    number(&ctx, over, a * 0.54, Merleg.ink, box)
                }
                if b > 0 {
                    let box = CGRect(x: 354 - b, y: -b, width: b, height: b)
                    ctx.fill(Path(box), with: .color(Merleg.ink))
                    number(&ctx, left, b * 0.67, Merleg.onInk, box)
                }
            }
        }
        .aspectRatio(374 / 260, contentMode: .fit)
        .frame(maxWidth: 440)
        .accessibilityHidden(true)  // the words under it say it
    }

    /// While a minute passes one number fades into the next.
    private func number(_ ctx: inout GraphicsContext, _ minutes: Double, _ size: Double, _ color: Color, _ box: CGRect) {
        for (n, share) in Balance.numbers(minutes) { ctx.draw(heavy("\(n)", size, color.opacity(share)), at: CGPoint(x: box.midX, y: box.midY)) }
    }
}

/// Before a lesson: the room to go to, in balance.
struct RoomBeam: View {
    let room: String

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 374
            ctx.scaleBy(x: k, y: k)
            BeamPen(width: 374, beam: 120, ground: 176).draw(&ctx, at: 187, angle: 0) { ctx in
                let wide = room.count > 3 ? 190.0 : 158, box = CGRect(x: 187 - wide / 2, y: -108, width: wide, height: 108)
                ctx.fill(Path(box), with: .color(Merleg.ink))
                ctx.draw(heavy(room, room.count > 3 ? 62 : 74, Merleg.onInk), at: CGPoint(x: box.midX, y: box.midY))
            }
        }
        .aspectRatio(374 / 180, contentMode: .fit)
        .frame(maxWidth: 440)
        .accessibilityHidden(true)
    }
}

/// Every subject at its own average, the support under the average of them all.
struct SubjectsBeam: View {
    let subjects: [AverageTopContent.SubjectWeight]
    let average: Double, text: String
    @Environment(\.redactionReasons) private var redacted

    var body: some View {
        Canvas { ctx, size in
            let pen = BeamPen(width: size.width, beam: 244, ground: 326), (side, places) = Balance.blocks(subjects.map(\.average), width: size.width, height: 236)
            let at = Balance.x(average, width: size.width), words = redacted.isEmpty  // a made-up subject's while it loads
            pen.draw(&ctx, at: at, angle: 0) { ctx in
                for (s, p) in zip(subjects, places) {
                    let box = CGRect(x: p.x - side / 2, y: -Double(p.level + 1) * (side + 2) + 2, width: side, height: side)
                    ctx.fill(Path(ellipseIn: box), with: .color(.grade(s.grade)))
                    guard words, side >= 22 else { continue }
                    let both = side >= 38, ink = Color.onGrade(s.grade)
                    ctx.draw(heavy(String(s.name.prefix(3)), side * 0.36, ink, .heavy), at: CGPoint(x: box.midX, y: box.midY - (both ? side * 0.16 : 0)))
                    if both { ctx.draw(Text(s.average.hu2).font(.system(size: side * 0.27, weight: .semibold)).foregroundStyle(ink), at: CGPoint(x: box.midX, y: box.midY + side * 0.22)) }
                }
            }
            if words { BeamNumber.draw(&ctx, text, Merleg.ink, at: at, right: at < size.width * 0.5 ? 1 : 0, ground: pen.ground, width: size.width) }
        }
        .frame(height: 330)
        .accessibilityHidden(true)  // the average's own words are under it, each subject in its row
    }
}

enum BeamNumber {
    /// Beside the support, on the side it leaves free: `right` 0…1.
    static func draw(_ ctx: inout GraphicsContext, _ text: String, _ color: Color, at: Double, right: Double, ground: Double, width: Double) {
        let number = ctx.resolve(heavy(text, size(at: at, right: right, width: width), color).monospacedDigit()), wide = number.measure(in: CGSize(width: 400, height: 200)).width
        ctx.draw(number, at: CGPoint(x: -3 + right * (width + 3 - wide), y: ground + 3), anchor: .bottomLeading)
    }
    /// "4,00" is 2.13 times as wide as large: smaller where the support's foot (38 to each side) leaves it less on a narrow phone.
    static func size(at: Double, right: Double, width: Double) -> Double {
        let free = (at - 38) * (1 - right) + (width - at - 38) * right
        return max(24, min(66, free / 2.13))
    }
}

/// A subject's grades on the beam, and what one more would do: it falls, the beam tips, the support walks to the new average, and
/// that is the number beside it.
struct WhatIfBeam: View {
    let grades: [Balance.Weight]
    let whatIf: [WhatIf]
    /// The subject's average, which a grade without a weight can be too.
    let own: Double?
    private static let margin: CGFloat = 20
    @State private var model = Model()
    /// It is drawn again and again only until it has come to rest.
    @State private var moving = false
    @Environment(\.accessibilityReduceMotion) private var still

    /// Its state between two frames. Not observed: the timeline asks for each frame.
    @MainActor final class Model {
        var balance = Balance([])
        private var last: Date?
        private var shown: [Int: Balance.Ball] = [:]
        private var right = 0.0
        private let thud = UIImpactFeedbackGenerator(style: .rigid)

        private var grades: [Balance.Weight]?, whatIf: [WhatIf] = []

        /// Asked for at each drawing: it does something only when what is on the beam has changed.
        func show(_ grades: [Balance.Weight], _ whatIf: [WhatIf], still: Bool) {
            if grades != self.grades {
                balance = Balance(grades)
                balance.set(whatIf)
                finish()
            } else if whatIf != self.whatIf {
                balance.set(whatIf)
                last = nil
                if still { finish() } else { thud.prepare() }
            }
            (self.grades, self.whatIf) = (grades, whatIf)
        }
        /// With these on it: a new one may not have been drawn yet, and the drawing must not stop before it.
        func isAtRest(with whatIf: [WhatIf]) -> Bool { whatIf == self.whatIf && balance.isSettled }
        private func finish() { balance.advance(20); shown = [:]; right = balance.support < 3 ? 1 : 0 }

        func frame(at date: Date) {
            let dt = min(max(last.map { date.timeIntervalSince($0) } ?? 0, 0), 0.1), landed = balance.landings
            last = date
            balance.advance(dt)
            if balance.landings > landed { thud.impactOccurred(intensity: min(1, 0.45 + Double(balance.lastPercent) / 500)) }
            right += ((balance.support < 2.95 ? 1 : balance.support > 3.2 ? 0 : right.rounded()) - right) * min(1, 9 * dt)
        }

        /// Where each is drawn: those already there move over to a new place, at the falling one's pace.
        func balls(width: Double, height: Double) -> [Balance.Ball] {
            let now = balance.balls(width: width, height: height).map { ball -> Balance.Ball in
                guard !balance.isSettled, let old = shown[ball.id] else { return ball }
                var b = ball
                (b.x, b.y, b.radius) = (old.x + (ball.x - old.x) * 0.2, old.y + (ball.y - old.y) * 0.2, old.radius + (ball.radius - old.radius) * 0.2)
                return b
            }
            shown = Dictionary(uniqueKeysWithValues: now.map { ($0.id, $0) })
            return now
        }
        var side: Double { balance.isSettled ? (balance.support < 3 ? 1 : 0) : right }
    }

    var body: some View {
        TimelineView(.animation(paused: !moving)) { time in
            Canvas { ctx, size in
                // wider than the beam: a tipped one's outer grade reaches over its end
                let model = model, width = size.width - 2 * Self.margin, pen = BeamPen(width: width, beam: 212, ground: 352)
                ctx.translateBy(x: Self.margin, y: 0)
                model.show(grades, whatIf, still: still)
                if moving { model.frame(at: time.date) }
                let now = model.balance.support
                pen.draw(&ctx, at: Balance.x(now, width: width), angle: model.balance.angle) { ctx in
                    for b in model.balls(width: width, height: 196) {
                        let r = b.radius, box = CGRect(x: b.x - r, y: -b.y - b.drop - r, width: 2 * r, height: 2 * r)
                        ctx.fill(Path(ellipseIn: box), with: .color(.grade(b.grade)))
                        if b.added { ctx.stroke(Path(ellipseIn: box.insetBy(dx: 2, dy: 2)), with: .color(Merleg.ink), lineWidth: r > 12 ? 4 : 2) }
                        if r > 6 { ctx.draw(heavy("\(b.grade)", r * 1.06, .onGrade(b.grade)), at: CGPoint(x: box.midX, y: box.midY)) }
                    }
                }
                if model.balance.hasWeights {
                    BeamNumber.draw(&ctx, now.hu2, Merleg.SubjectTop.fell(now, own) ? .unjustified : Merleg.ink, at: Balance.x(now, width: width), right: model.side, ground: pen.ground, width: width)
                }
            }
        }
        .padding(.horizontal, -Self.margin)
        .frame(height: 356)
        // also when it comes back into sight with a grade that was added meanwhile
        .task(id: whatIf) {
            guard !still, !model.isAtRest(with: whatIf) else { moving = false; return }  // it may have come to rest unseen
            moving = true
            while !model.isAtRest(with: whatIf) {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }  // the next one goes on
            }
            moving = false
        }
        .accessibilityHidden(true)  // the line under it says the averages
    }
}
