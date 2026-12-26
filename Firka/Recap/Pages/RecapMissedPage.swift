import SwiftUI

/// Lessons missed, a square for each, and the minutes late; a year without either gets a medal.
struct RecapMissedPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    private var m: YearRecap.Missed { recap.missed }

    /// "74", or "legalább 74" when KRÉTA doesn't say all of them.
    private var minutes: String { (m.unknownLates > 0 ? "legalább " : "") + "\(m.lateMinutes)" }

    var spoken: String {
        (m.lessons > 0 ? "\(m.lessons) óráról hiányoztál. " : "Egyetlen óráról sem hiányoztál. ")
            + (m.lates == 0 ? "Egyszer sem késtél." : "\(m.lates) alkalommal késtél" + (m.lateMinutes > 0 ? ", összesen \(minutes) percet." : "."))
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: spoken, line: RecapCopy.line(.missed, recap), on: on, after: 1.75) {
                if m.lessons > 0 { missed(on) } else if m.lates > 0 { onlyLate(on) } else {
                    RecapEmoji(emoji: "🏅", size: 150, on: on)
                    Text("Se hiányzás,\nse késés").font(.recapHero(96)).setSolid().foregroundStyle(Plakat.yellow).lineLimit(2).minimumScaleFactor(0.4).padding(.top, 12)
                }
            }
        }
    }

    @ViewBuilder private func missed(_ on: Bool) -> some View {
        RecapCounter(value: Double(m.lessons), on: on).font(.recapHero(200)).foregroundStyle(Plakat.yellow).lineLimit(1).minimumScaleFactor(0.5)
            .padding(.vertical, -24)
        Text("óráról hiányoztál").font(.recapTitle).lineLimit(2).minimumScaleFactor(0.6)
        RecapUnits(count: m.lessons, drawn: on ? Double(m.lessons) : 0).animation(on ? .easeOut(duration: 1.4) : nil, value: on)
            .frame(minHeight: 110, idealHeight: 110, maxHeight: 220).padding(.vertical, 20)
        VStack(alignment: .leading, spacing: 2) {
            Text(m.lates == 0 ? "Egyszer sem késtél" : m.lateMinutes > 0 ? "\(minutes) perc késés" : "\(m.lates) késés").font(.recapTitle)
            if m.lateMinutes > 0 { Text("\(m.lates) alkalommal").font(.recapBody) }
        }
        .opacity(on ? 1 : 0).enters(on, after: 0.6)
    }

    @ViewBuilder private func onlyLate(_ on: Bool) -> some View {
        RecapEmoji(emoji: "⏰", size: 120, on: on)
        RecapCounter(value: Double(m.lateMinutes > 0 ? m.lateMinutes : m.lates), on: on).font(.recapHero(200)).foregroundStyle(Plakat.yellow)
            .lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, -20)
        Text(m.lateMinutes == 0 ? "késés" : m.unknownLates > 0 ? "perc késés, legalább" : "perc késés").font(.recapTitle)
        if m.lateMinutes > 0 { Text("\(m.lates) alkalommal").font(.recapBody) }
    }
}

/// A square for every lesson missed.
private struct RecapUnits: View, Animatable {
    let count: Int
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let grid = RecapGrid(count, in: size, largest: 40), gap = grid.side * 0.16
            for i in 0..<min(count, Int(drawn)) {
                context.fill(Path(CGRect(x: Double(i % grid.columns) * grid.side, y: Double(i / grid.columns) * grid.side, width: grid.side - gap, height: grid.side - gap)),
                             with: .color(.white))
            }
        }
    }
}
