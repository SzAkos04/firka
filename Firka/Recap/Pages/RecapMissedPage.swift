import SwiftUI

/// Lessons missed as the holes of a cheese, minutes late run off on a clock; a year without either gets a medal.
struct RecapMissedPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var m: YearRecap.Missed { recap.missed }

    /// "74", or "legalább 74" when KRÉTA doesn't say all of them.
    private var minutes: String { (m.unknownLates > 0 ? "legalább " : "") + "\(m.lateMinutes)" }

    var spoken: String {
        (m.lessons > 0 ? "\(m.lessons) óráról hiányoztál. " : "Egyetlen óráról sem hiányoztál. ")
            + (m.lates == 0 ? "Egyszer sem késtél." : "\(m.lates) alkalommal késtél" + (m.lateMinutes > 0 ? ", összesen \(minutes) percet." : "."))
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapBPage(spoken: "\(spoken) \(RecapCopy.line(.missed, recap))") {
                VStack(spacing: 20) {
                    if m.lessons > 0 { missed(on) } else if m.lates > 0 { onlyLate(on) } else { always(on) }
                    RecapBLine(.missed, recap, on: on, after: 1.75)
                }
            }
        }
    }

    @ViewBuilder private func missed(_ on: Bool) -> some View {
        RecapBCheese(count: m.lessons, on: on).frame(minHeight: 120, idealHeight: 120, maxHeight: 200).padding(.vertical, 12)
            .rotationEffect(.degrees(-4))
        VStack(spacing: 0) {
            RecapCounter(value: Double(m.lessons), on: on).font(Self.hero).lineLimit(1).minimumScaleFactor(0.5).frame(height: 116)
            Text("óráról hiányoztál").font(.recapTitle).lineLimit(2).minimumScaleFactor(0.6)
        }
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        row {
            if m.lates > 0 {
                clock(on).frame(width: 72, height: 72)
                late
            } else {
                Image(systemName: "checkmark.circle.fill").font(.title2)
                Text("Egyszer sem késtél").font(.system(.title2, design: .rounded, weight: .heavy))
            }
        }
        .opacity(on ? 1 : 0)
        .animation(on ? .easeOut(duration: 0.4).delay(0.3) : nil, value: on)
    }

    @ViewBuilder private func onlyLate(_ on: Bool) -> some View {
        clock(on).frame(minHeight: 170, idealHeight: 170, maxHeight: 250)
            .scaleEffect(on ? 1 : 0.6)
            .animation(on ? .spring(duration: 0.5, bounce: 0.4) : nil, value: on)
        VStack(spacing: 4) {
            RecapCounter(value: Double(m.lateMinutes > 0 ? m.lateMinutes : m.lates), on: on).font(Self.hero).lineLimit(1).minimumScaleFactor(0.5)
                .frame(height: 116)
            Text(m.lateMinutes == 0 ? "késés" : m.unknownLates > 0 ? "perc késés, legalább" : "perc késés").font(.recapTitle)
            if m.lateMinutes > 0 { Text("\(m.lates) alkalommal").font(.recapBody) }
        }
    }

    private static let hero = Font.system(size: 124, weight: .black, design: .rounded)

    private var late: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .center : .leading, spacing: 2) {
            Text(m.lateMinutes > 0 ? "\(minutes) perc késés" : "\(m.lates) késés").font(.system(.title2, design: .rounded, weight: .heavy))
            if m.lateMinutes > 0 { Text("\(m.lates) alkalommal").font(.recapBody) }
        }
    }

    private func clock(_ on: Bool) -> some View {
        RecapBClock(minutes: on ? Double(m.lateMinutes > 0 ? m.lateMinutes : 5) : 0, known: m.lateMinutes > 0)
            .animation(on ? .easeInOut(duration: 1.3).delay(0.3) : nil, value: on)
    }

    @ViewBuilder private func always(_ on: Bool) -> some View {
        RecapBMedal().frame(width: 230, height: 330)
            .rotationEffect(.degrees(on ? 0 : -38), anchor: .top)
            .offset(y: on ? 0 : -460)
            .animation(on ? .spring(duration: 0.9, bounce: 0.5) : nil, value: on)
        Text("Se hiányzás,\nse késés").font(.recapTitle).lineLimit(3).minimumScaleFactor(0.5)
            .opacity(on ? 1 : 0)
            .animation(on ? .easeOut(duration: 0.4).delay(1) : nil, value: on)
    }
}

private struct RecapBCheese: View {
    let count: Int, on: Bool
    var body: some View {
        GeometryReader { geo in  // the holes once per size, not at every step of the animation
            RecapBSlab(holes: RecapB.holes(count, in: CGSize(width: geo.size.width - 28, height: geo.size.height - 20 - 24)), t: on ? 1 : 0)
                .animation(on ? .easeInOut(duration: 1.4).delay(0.1) : nil, value: on)
        }
    }
}

/// A slab of cheese; `t`: how many of its holes are there yet.
private struct RecapBSlab: View, Animatable {
    let holes: [CGRect]
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        Canvas { c, size in
            let slab = CGRect(x: 0, y: 0, width: size.width, height: size.height - 20)
            let shape = { (r: CGRect) in Path(roundedRect: r, cornerRadius: 26, style: .continuous) }
            c.fill(shape(slab.offsetBy(dx: 0, dy: 20)), with: .color(Color(hex: 0xD9861A)))
            c.fill(shape(slab), with: .color(RecapB.yellow))
            for (i, h) in holes.enumerated() {
                // each opens as the pass reaches it, the last ones a little late
                let open = min(max((t * 1.25 - Double(i) / Double(holes.count)) / 0.25, 0), 1)
                guard open > 0 else { continue }
                let hole = h.offsetBy(dx: 14, dy: 12).insetBy(dx: h.width / 2 * (1 - open), dy: h.width / 2 * (1 - open))
                c.fill(Path(ellipseIn: hole), with: .color(Color(hex: 0xB8650B)))
                var inside = c
                inside.clip(to: Path(ellipseIn: hole))
                inside.fill(Path(ellipseIn: hole.offsetBy(dx: 0, dy: hole.height * 0.16)), with: .color(Color(hex: 0xEBA52A)))
            }
        }
    }
}

/// A wall clock whose hand has run `minutes`: every full round tints the face, the rest is a slice;
/// neither when nobody recorded them (not `known`).
private struct RecapBClock: View, Animatable {
    nonisolated var minutes: Double
    let known: Bool
    nonisolated var animatableData: Double { get { minutes } set { minutes = newValue } }

    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2, mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let at = { (m: Double, d: Double) in CGPoint(x: mid.x + r * d * sin(m * .pi / 30), y: mid.y - r * d * cos(m * .pi / 30)) }
            let disc = { (d: Double) in Path(ellipseIn: CGRect(x: mid.x - r * d, y: mid.y - r * d, width: 2 * r * d, height: 2 * r * d)) }
            c.fill(disc(1), with: .color(RecapB.ink))
            c.fill(disc(0.92), with: .color(minutes >= 60 ? Color(hex: 0xFFC4BE) : .white))
            if known { c.fill(Path { p in
                p.move(to: mid)
                p.addArc(center: mid, radius: r * 0.92, startAngle: .degrees(-90), endAngle: .degrees(minutes.truncatingRemainder(dividingBy: 60) * 6 - 90), clockwise: false)
            }, with: .color(Color(hex: 0xF0564A))) }
            for i in 0..<12 {
                c.stroke(Path { $0.addLines([at(Double(i) * 5, 0.84), at(Double(i) * 5, i % 3 == 0 ? 0.68 : 0.76)]) }, with: .color(RecapB.ink),
                         style: StrokeStyle(lineWidth: r * 0.05, lineCap: .round))
            }
            c.stroke(Path { $0.addLines([mid, at(minutes, 0.72)]) }, with: .color(RecapB.ink), style: StrokeStyle(lineWidth: r * 0.08, lineCap: .round))
            c.stroke(Path { $0.addLines([mid, at(40 + minutes / 12, 0.45)]) }, with: .color(RecapB.ink), style: StrokeStyle(lineWidth: r * 0.1, lineCap: .round))
            c.fill(disc(0.09), with: .color(RecapB.ink))
        }
    }
}

/// A gold medal with a zero, hanging on its ribbon.
private struct RecapBMedal: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ForEach([-1.0, 1], id: \.self) { side in  // the ribbon's two bands, up past the frame
                let band = { (from: Double, to: Double) in
                    Path { $0.addLines([CGPoint(x: w / 2 + side * from, y: h - w + 14), CGPoint(x: w / 2 + side * (from + 100), y: -140),
                                        CGPoint(x: w / 2 + side * (to + 100), y: -140), CGPoint(x: w / 2 + side * to, y: h - w + 14)]) }
                }
                band(-24, 34).fill(Color(hex: 0xE11D48))
                band(-3, 13).fill(.white)
            }
            Circle().fill(RecapB.yellow).strokeBorder(Color(hex: 0xD9861A), lineWidth: 13)
                .overlay { Text("0").font(.system(size: 168, weight: .black, design: .rounded)).foregroundStyle(RecapB.ink) }
                .frame(width: w, height: w).position(x: w / 2, y: h - w / 2)
        }
    }
}
