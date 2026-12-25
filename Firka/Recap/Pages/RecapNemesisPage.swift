import SwiftUI

/// The hardest subject on a fight poster, slapped on the wall. The better its average, the meeker the opponent.
struct RecapNemesisPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var spoken: String {
        guard let n = recap.nemesis else { return "" }
        return "Az év ellenfele: \(n.subject.name). Az átlagod \(n.average.hu2)."
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapBPage(spoken: "\(spoken) \(RecapCopy.line(.nemesis, recap))") {
                if let n = recap.nemesis {
                    VStack(spacing: 24) {
                        poster(n, on)
                        RecapBLine(.nemesis, recap, on: on, after: 1.5)
                    }
                }
            }
        }
    }

    private func poster(_ n: YearRecap.Score, _ on: Bool) -> some View {
        let mood = RecapBMonster.Mood(n.average)
        return VStack(spacing: 0) {
            Text("Az év ellenfele".uppercased()).font(.system(size: 42, weight: .black).width(.compressed)).lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 10) {
                ForEach(0..<2, id: \.self) { i in
                    if i == 1 { Image(systemName: "star.fill").font(.system(size: 13)) }
                    Rectangle().frame(height: 4)
                }
            }
            .padding(.vertical, 4)
            RecapBMonster(mood: mood, color: .grade(Rounding().grade(n.average)))
                .aspectRatio(200 / 180, contentMode: .fit)
                .scaleEffect(mood == .meek ? 0.62 : 1, anchor: .bottom)
                .offset(y: on ? 0 : 260)
                .animation(on ? .spring(duration: 0.55, bounce: 0.4).delay(0.45) : nil, value: on)
                .frame(maxWidth: .infinity, minHeight: 150, idealHeight: 150, maxHeight: 185, alignment: .bottomLeading)
                .clipped()
                .layoutPriority(-1)  // the texts first, then all that is left
            .overlay(alignment: .topTrailing) {  // what it says is the average
                Text(n.average.hu2).font(.system(size: 52, weight: .black, design: .rounded)).monospacedDigit()
                    .frame(width: 144, height: 84)
                    .background { RecapBBubble().fill(.white).stroke(RecapB.ink, style: StrokeStyle(lineWidth: 5, lineJoin: .round)) }
                    .rotationEffect(.degrees(5))
                    .scaleEffect(on ? 1 : 0, anchor: .bottomLeading)
                    .animation(on ? .spring(duration: 0.4, bounce: 0.5).delay(0.95) : nil, value: on)
                    .offset(x: 12, y: 6)
            }
            Rectangle().frame(height: 6)
            RecapBName(n.subject.name.uppercased(), size: 72, width: .compressed, design: .default).padding(.top, 6)
        }
        .foregroundStyle(RecapB.ink)
        .padding(18)
        .background {
            Rectangle().fill(Color(hex: 0xFFF1D0))
            Rectangle().strokeBorder(RecapB.ink, lineWidth: 3).padding(7)
        }
        .environment(\.colorScheme, .light)  // paper, and the grades' light colours on it
        .frame(maxWidth: 400)
        .rotationEffect(.degrees(on ? -2.5 : 9))
        .scaleEffect(on ? 1 : 1.7).opacity(on ? 1 : 0)
        .animation(on ? .spring(duration: 0.45, bounce: 0.3) : nil, value: on)
    }
}

/// A horned blob in 200 × 180 units.
private struct RecapBMonster: View {
    enum Mood {
        case fierce, grumpy, meek
        /// The bands the page's jokes have (RecapCopy).
        init(_ average: Double) { self = average.hundredths >= 450 ? .meek : average.hundredths >= 350 ? .grumpy : .fierce }
    }
    let mood: Mood
    let color: Color

    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 200, y: size.width / 200)
            let ink = GraphicsContext.Shading.color(RecapB.ink), line = StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
            let pt = { (x: Double, y: Double) in CGPoint(x: x, y: y) }
            func draw(_ p: Path, _ fill: Color) {
                c.fill(p, with: .color(fill))
                c.stroke(p, with: ink, style: line)
            }
            for s in [-1.0, 1] {  // horns
                draw(Path { p in
                    p.move(to: pt(100 + s * 34, 52))
                    p.addQuadCurve(to: pt(100 + s * 78, 8), control: pt(100 + s * 72, 44))
                    p.addQuadCurve(to: pt(100 + s * 66, 78), control: pt(100 + s * 98, 58))
                }, .white)
            }
            draw(Path { p in  // the body, on past the floor it stands behind: it jumps a little
                p.move(to: pt(18, 300))
                p.addLine(to: pt(18, 200))
                p.addCurve(to: pt(100, 34), control1: pt(14, 90), control2: pt(48, 34))
                p.addCurve(to: pt(182, 200), control1: pt(152, 34), control2: pt(186, 90))
                p.addLine(to: pt(182, 300))
            }, color)
            let look = mood == .meek ? 7.0 : 0
            for s in [-1.0, 1] {  // eyes and brows
                let r = mood == .meek ? 21.0 : 23
                draw(Path(ellipseIn: CGRect(x: 100 + s * 30 - r, y: 88 - r, width: 2 * r, height: 2 * r)), .white)
                c.fill(Path(ellipseIn: CGRect(x: 100 + s * 24 - 8 + look, y: 92 - 8 + look / 2, width: 16, height: 16)), with: ink)
                let (outer, inner) = switch mood { case .fierce: (54.0, 80.0); case .grumpy: (68, 72); case .meek: (62, 50) }
                c.stroke(Path { $0.addLines([pt(100 + s * 60, outer), pt(100 + s * 12, inner)]) }, with: ink, style: StrokeStyle(lineWidth: 12, lineCap: .round))
            }
            switch mood {
            case .fierce:
                let mouth = Path { p in
                    p.move(to: pt(54, 126))
                    p.addQuadCurve(to: pt(146, 126), control: pt(100, 142))
                    p.addQuadCurve(to: pt(54, 126), control: pt(100, 206))
                }
                c.fill(mouth, with: ink)
                for x in [66.0, 88, 112, 134] {
                    c.fill(Path { $0.addLines([pt(x - 9, 126 + 6), pt(x + 9, 126 + 6), pt(x, 150)]) }, with: .color(.white))
                }
                c.stroke(mouth, with: ink, style: line)
            case .grumpy:
                c.stroke(Path { p in
                    p.move(to: pt(68, 148))
                    p.addQuadCurve(to: pt(132, 148), control: pt(100, 124))
                }, with: ink, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                c.fill(Path { $0.addLines([pt(112, 140), pt(126, 144), pt(121, 126)]) }, with: .color(.white))
            case .meek:
                c.stroke(Path { p in
                    p.move(to: pt(78, 134))
                    p.addCurve(to: pt(122, 134), control1: pt(90, 150), control2: pt(108, 122))
                }, with: ink, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                draw(Path { p in  // a drop of sweat
                    p.move(to: pt(160, 62))
                    p.addQuadCurve(to: pt(160, 92), control: pt(136, 90))
                    p.addQuadCurve(to: pt(160, 62), control: pt(184, 90))
                }, Color(hex: 0x9BE1FF))
            }
        }
        .padding(.bottom, -40)
    }
}

/// A speech bubble, its tail towards the lower left.
private struct RecapBBubble: Shape {
    func path(in r: CGRect) -> Path {
        Path(roundedRect: r, cornerRadius: 30, style: .continuous).union(Path {
            $0.addLines([CGPoint(x: 24, y: r.maxY - 12), CGPoint(x: 2, y: r.maxY + 26), CGPoint(x: 58, y: r.maxY - 4)])
            $0.closeSubpath()
        })
    }
}
