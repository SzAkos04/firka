import SwiftUI

/// Mérleg's beam, worked out: an average is the point where its grades are in balance. What falls on it tips it, and the support
/// walks to where it is level again. The views only draw it (MerlegBeam.swift).
struct Balance {
    struct Weight: Equatable { var grade: Int, percent: Int }

    /// Something on the beam, or on its way there.
    private struct Item {
        let id: Int, weight: Weight, added: Bool
        /// Above its place, and how fast it falls.
        var drop = 0.0, speed = 0.0
        var landed = true
    }
    private var items: [Item]
    private var made: Int
    private var whatIf: [WhatIf] = []
    /// Since something last landed or was taken away.
    private var quiet = 10.0
    private var spin = 0.0

    /// Where it is held up, as an average: 1…5.
    private(set) var support: Double
    /// In radians, its right side down.
    private(set) var angle = 0.0
    private(set) var isSettled = true
    /// How many have landed, for the thud, and the last one's weight.
    private(set) var landings = 0, lastPercent = 100

    /// The number under it stays clear of its lower end.
    static let steepest = 0.21
    private static let gravity = 1700.0, from = 290.0

    init(_ grades: [Weight]) {
        items = grades.enumerated().map { Item(id: $0, weight: $1, added: false) }
        made = grades.count
        support = Self.mean(items) ?? 3
    }

    /// As `WeightedMean`: whole numbers, divided once, so it ends exactly on the average shown elsewhere.
    private static func mean(_ items: [Item]) -> Double? {
        let (sum, all) = items.filter(\.landed).reduce((0.0, 0.0)) { ($0.0 + Double($1.weight.grade) * Double($1.weight.percent), $0.1 + Double($1.weight.percent)) }
        return all > 0 ? sum / all : nil
    }
    var hasWeights: Bool { items.contains { $0.landed && $0.weight.percent > 0 } }

    /// The made-up grades there should be: new ones fall, missing ones are gone.
    mutating func set(_ new: [WhatIf]) {
        guard new != whatIf else { return }
        var added = items.filter(\.added)
        items.removeAll(where: \.added)
        let same = zip(new, whatIf).prefix { $0 == $1 }.count
        if new.count < whatIf.count {
            // one taken back from among them: those after it stay as they are
            let gone = whatIf.count - new.count
            added.removeSubrange(same..<min(same + gone, added.count))
            quiet = 0.45
        }
        if added.map(\.weight) != new.prefix(added.count).map({ Weight(grade: $0.grade, percent: $0.weight) }) { added = [] }
        for w in new.dropFirst(added.count) {
            added.append(Item(id: made, weight: .init(grade: w.grade, percent: w.weight), added: true, drop: Self.from, speed: 160, landed: false))
            made += 1
        }
        items += added
        (whatIf, isSettled) = (new, false)
    }

    /// In steps short enough to be the same at any frame rate.
    mutating func advance(_ seconds: Double) {
        guard !isSettled else { return }
        let step = 1.0 / 240
        for _ in 0..<max(1, Int((seconds / step).rounded())) where !isSettled { tick(step) }
    }

    private mutating func tick(_ dt: Double) {
        quiet += dt
        for i in items.indices where items[i].drop > 0 || items[i].speed != 0 {
            items[i].speed += Self.gravity * dt
            items[i].drop -= items[i].speed * dt
            guard items[i].drop <= 0 else { continue }
            let hit = items[i].speed, w = items[i].weight
            (items[i].drop, items[i].speed) = (0, hit > 110 ? -hit * 0.2 : 0)
            guard !items[i].landed else { continue }
            items[i].landed = true
            quiet = 0
            spin += (Double(w.grade) - support) * hit * Double(w.percent) / 100 * 6.7e-4
            (landings, lastPercent) = (landings + 1, w.percent)
        }
        guard let mean = Self.mean(items) else { 
            (angle, spin, isSettled) = (0, 0, items.allSatisfy(\.landed))
            if isSettled { support = 3 }
            return
        }
        let pull = items.filter(\.landed).reduce(0.0) { $0 + (Double($1.weight.grade) - support) * Double($1.weight.percent) / 100 }
        spin += ((min(max(pull * 0.075, -0.19), 0.19) - angle) * 74 - spin * 7.5) * dt
        angle += spin * dt
        if abs(angle) > Self.steepest { (angle, spin) = (angle > 0 ? Self.steepest : -Self.steepest, 0) }
        guard quiet > 0.85 else { return }
        support += (mean - support) * min(1, 4.2 * dt)
        if abs(mean - support) < 0.001, abs(angle) < 0.002, abs(spin) < 0.01, items.allSatisfy({ $0.landed && $0.drop == 0 && $0.speed == 0 }) {
            (support, angle, spin, isSettled) = (mean, 0, 0, true)
        }
    }

    // MARK: Where things stand

    /// From the beam's ends to the 1 and the 5.
    private static let inset = 27.0
    static func x(_ value: Double, width: Double) -> Double { inset + (min(max(value, 1), 5) - 1) / 4 * (width - 2 * inset) }

    struct Ball: Equatable {
        var id: Int, grade: Int, added: Bool
        /// Its middle: along the beam, and above it.
        var x: Double, y: Double, radius: Double
        /// Still above its place by this much.
        var drop: Double
    }

    /// The grades one over the other at their values, a heavier one larger; many of one grade side by side, and all of them smaller
    /// once they wouldn't fit under `height`.
    func balls(width: Double, height: Double) -> [Ball] {
        func radius(_ i: Item) -> Double { 25 * (Double(min(max(i.weight.percent, 25), 400)) / 100).squareRoot() }
        let groups = (1...5).map { g in items.filter { $0.weight.grade == g } }.filter { !$0.isEmpty }
        let columns = groups.map { $0.count <= 3 ? 1 : min(4, Int((Double($0.count) / 2).squareRoot().rounded(.up))) }
        let steps = groups.map { ($0.map(radius).max() ?? 0) * 2 + 2 }
        var k = 1.0
        for (i, group) in groups.enumerated() {
            var tall = Array(repeating: 0.0, count: columns[i])
            for (n, item) in group.enumerated() { tall[n % columns[i]] += radius(item) * 2 + 2 }
            k = min(k, height / (tall.max() ?? 1), ((width - 2 * Self.inset) / 4 - 10) / (Double(columns[i]) * steps[i]))
        }
        return groups.enumerated().flatMap { i, group -> [Ball] in
            let step = steps[i] * k, wide = step * Double(columns[i])
            let middle = min(max(Self.x(Double(group[0].weight.grade), width: width), wide / 2), width - wide / 2)
            var top = Array(repeating: 0.0, count: columns[i])
            return group.enumerated().map { n, item in
                let c = n % columns[i], r = radius(item) * k
                defer { top[c] += 2 * r + 2 * k }
                return Ball(id: item.id, grade: item.weight.grade, added: item.added, x: middle + (Double(c) - Double(columns[i] - 1) / 2) * step, y: top[c] + r, radius: r, drop: item.drop)
            }
        }
    }

    /// As wide as high, standing at `values`, over each other where they'd overlap: the largest that stay under `height`.
    static func blocks(_ values: [Double], width: Double, height: Double) -> (side: Double, places: [(x: Double, level: Int)]) {
        let order = values.indices.sorted { values[$0] < values[$1] }
        for side in stride(from: 46.0, through: 8, by: -2) {
            var levels: [[Double]] = [], places = Array(repeating: (x: 0.0, level: 0), count: values.count)
            for i in order {
                let at = min(max(x(values[i], width: width), side / 2), width - side / 2)
                let level = levels.firstIndex { $0.allSatisfy { abs($0 - at) >= side + 2 } } ?? levels.count
                if level == levels.count { levels.append([]) }
                levels[level].append(at)
                places[i] = (at, level)
            }
            if Double(levels.count) * (side + 2) <= height || side == 8 { return (side, places) }
        }
        return (8, [])
    }

    // MARK: A lesson's minutes

    /// The beam's angle with the minutes over on its left and those left on its right: level at half-time.
    static func tilt(over: Double, left: Double) -> Double { over + left > 0 ? 0.28 * (left - over) / (over + left) : 0 }
    /// The whole numbers a passing minute is between, each as strong as it is near; a whole minute is one number.
    static func numbers(_ minutes: Double) -> [(Int, Double)] {
        let low = minutes.rounded(.down), up = minutes - low
        return [(Int(low), 1 - up), (Int(low) + 1, up)].filter { $0.1 > 0.01 }
    }
    /// How large a square that many minutes are; its area is their share.
    static func side(_ minutes: Double, of all: Double) -> Double { minutes > 0 && all > 0 ? max(46, (minutes / all).squareRoot() * 158) : 0 }
}

extension DayContent {
    /// A lesson of a day, in Mérleg's week strip.
    struct Block: Equatable {
        enum Kind { case over, ahead, cancelled }
        var kind: Kind, test: Bool
    }

    /// A week's days, the first lesson first, without hidden ones and the school calendar's events. A place is a lesson's number, the
    /// same on every day, so a free period is nil; of two at one time the one that is held. Without numbers (a university) one after the other.
    static func load(_ lessons: [Lesson], tests: Set<Lesson.Occurrence>, isHidden: (Lesson) -> Bool, now: Date) -> [Date: [Block?]] {
        let days = Dictionary(grouping: lessons.filter { !$0.isEvent && !isHidden($0) }) { $0.start.startOfDay }.mapValues { $0.sorted { $0.start < $1.start } }
        let first = days.values.joined().compactMap(\.number).min() ?? 0
        let placed = days.mapValues { day -> [Int: Block] in
            let numbered = day.allSatisfy { $0.number != nil }
            return Dictionary(day.enumerated().map { i, l in
                (numbered ? l.number! - first : i, Block(kind: l.cancelled ? .cancelled : l.end <= now ? .over : .ahead, test: !l.cancelled && tests.contains(l.occurrence)))
            }) { $0.kind == .cancelled ? $1 : $0 }
        }
        let rows = (placed.values.flatMap(\.keys).max() ?? -1) + 1
        return placed.mapValues { day in (0..<rows).map { day[$0] } }
    }
    /// How many of them are held.
    static func count(_ load: [Block?]) -> Int { load.count { $0 != nil && $0?.kind != .cancelled } }
}
