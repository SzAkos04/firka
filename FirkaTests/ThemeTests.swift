import SwiftUI
import Testing
@testable import Firka

@Suite("Themes")
struct ThemeTests {
    static let modes: [UIUserInterfaceStyle] = [.light, .dark]

    @Test("the bar's cover leaves a large title be, and is all of the bar once rows are under it")
    func barCover() {
        #expect(BarCover.height(bar: 150, status: 44, under: false) == 44 + BarCover.line, "at rest under a large title")
        #expect(BarCover.height(bar: 150, status: 44, under: true) == 150, "rows under a search field too")
        #expect(BarCover.height(bar: 60, status: 44, under: false) == 60, "a sheet's bar has no status bar over it")
        #expect(BarCover.height(bar: 0, status: 44, under: true) == 0, "a list lower on its page, under no bar")
    }

    @Test("Kihegyezve unless another is saved; an unknown one is Kihegyezve too")
    func saved() {
        let d = PersonalizationTests().fresh()
        #expect(Personalization(defaults: d).theme == .kihegyezve)
        for t in AppTheme.allCases {
            Personalization(defaults: d).theme = t
            #expect(Personalization(defaults: d).theme == t, "kept")
        }
        d.set("neon", forKey: Pref.theme)
        #expect(Personalization(defaults: d).theme == .kihegyezve)
    }

    @Test("an accent an older version saved is forgotten, and changes nothing")
    func oldAccent() {
        let d = PersonalizationTests().fresh()
        d.set("custom", forKey: "accentColor"); d.set(0xE0457B, forKey: "customAccent")
        #expect(Personalization(defaults: d).theme == .kihegyezve)
        #expect(d.object(forKey: "accentColor") == nil && d.object(forKey: "customAccent") == nil)
    }

    @Test("every theme's texts read on every ground they stand on", arguments: AppTheme.allCases, modes)
    func contrast(_ t: AppTheme, _ mode: UIUserInterfaceStyle) {
        let s = t.style
        func reads(_ what: String, _ a: Color, _ b: Color, _ least: Double = 4.5) {
            let c = ColorTests().contrast(a, b, mode)
            #expect(c >= least, "\(what): \(c)")
        }
        for (ground, bg) in [("background", s.background), ("card", s.card), ("the row on now", s.now)] {
            reads("text on \(ground)", .primary, bg)
            reads("second text on \(ground)", s.second, bg)
            reads("accent on \(ground)", s.accent, bg)
            for c in [Color.justified, .unjustified, .pending] { reads("a state on \(ground)", c, bg) }
        }
        reads("a picked day", Color(.systemBackground), s.accent)
        reads("text on the lesson card", s.onHero, s.hero)
        reads("the substitute on it", s.onChip, s.chip)
        reads("a neutral tile", s.second, s.tile)
        reads("the card on the background, or its edge is lost", s.card, s.background, 1.05)
    }

    @Test("the whole week: every lesson, its room, the time now and today read, in every theme", arguments: AppTheme.allCases, modes)
    func week(_ t: AppTheme, _ mode: UIUserInterfaceStyle) throws {
        let s = t.style
        for state in BlockLook.State.allCases {
            let look = t.block(state), ground = look.fill == .clear ? s.background : look.fill
            #expect(ColorTests().contrast(look.marked ? Kockas.onMarker : look.ink, look.marked ? Kockas.marker : ground, mode) >= 4.5, "\(state): the name")
            #expect(ColorTests().contrast(look.second, ground, mode) >= 4.5, "\(state): the room")
            #expect(UIColor(look.fill).resolvedColor(with: UITraitCollection(userInterfaceStyle: mode)).cgColor.alpha == 1, "\(state): the line of the time now would cross its name")
        }
        #expect(ColorTests().contrast(t.week.onChip, t.week.chip, mode) >= 4.5, "the time now")
        #expect(t.block(.now).fill != t.block(.ahead).fill || t.block(.now).marked, "the lesson on now stands out")
    }

    @Test("a new grade turns over like a card: the ? until it is edge-on, then the grade, flat at both ends")
    func turningBadge() {
        #expect(TurningBadge.side(0) == (false, 0))
        #expect(TurningBadge.side(0.49).back == false && TurningBadge.side(0.5) == (true, -90))
        #expect(TurningBadge.side(1) == (true, 0))
    }

    @Test("the bundled fonts are there, with every Hungarian letter")
    func fonts() throws {
        for name in ThemeFont.lexendFiles + ThemeFont.geologicaFiles {
            let f = try #require(UIFont(name: name, size: 17), "\(name) isn't in the bundle or in UIAppFonts")
            let has = f.fontDescriptor.object(forKey: .characterSet) as? CharacterSet
            let missing = "ÁÉÍÓÖŐÚÜŰáéíóöőúüű0123456789,:–„”−".unicodeScalars.filter { has?.contains($0) != true }
            #expect(missing.isEmpty, "\(name): \(missing)")
        }
    }

    @Test("a large title fits a 375 pt phone in every theme", arguments: AppTheme.allCases)
    func titlesFit(_ t: AppTheme) {
        for title in ["Szia, Annamária!", "Személyre szabás", "Számonkérések", "Házi feladatok", "Hiányzások"] {
            let w = (title as NSString).size(withAttributes: [.font: t.style.largeTitle(.large)]).width
            #expect(w <= 335, "\(title): \(w)")
            #expect(t.style.largeTitleFits(title, .large, in: 320), "\(title) with Display Zoom")
        }
        #expect(t.style.largeTitle(.large, in: 414) == t.style.largeTitle(.large), "only on a narrower one smaller")
    }

    @Test("titles grow with the text size, up to a limit", arguments: AppTheme.allCases)
    func titlesGrow(_ t: AppTheme) {
        let (small, usual, huge) = (t.style.largeTitle(.small).pointSize, t.style.largeTitle(.large).pointSize, t.style.largeTitle(.accessibility5).pointSize)
        #expect(small < usual && usual < huge && huge <= usual * 1.6)
    }

    @Test("a part of a week's block keeps within its round corners", arguments: AppTheme.allCases)
    func blockParts(_ t: AppTheme) {
        let r = CGRect(x: 0, y: 0, width: 60, height: 80), radius = t.block(.now).radius, corner = CGPoint(x: 0.3, y: 0.3)
        let whole = BlockPart(radius: radius).path(in: r), half = BlockPart(radius: radius, height: 40).path(in: r)
        let line = BlockPart(radius: radius, left: 3, width: 3).path(in: r)
        #expect(whole.contains(corner) == (radius == 0) && half.contains(corner) == (radius == 0))
        #expect(half.contains(CGPoint(x: 59, y: 38)) && !half.contains(CGPoint(x: 30, y: 41)), "over all its width, down to the time now")
        #expect(line.contains(CGPoint(x: 4.5, y: 75)) && !line.contains(CGPoint(x: 2, y: 40)) && !line.contains(CGPoint(x: 7, y: 40)))
        #expect(BlockPart(radius: radius, height: 0).path(in: r).boundingRect.height < 0.01, "nothing passed, nothing drawn")
    }
}

/// What the lesson card says, worked out once for every theme.
@Suite("The lesson card's words")
struct NowContentTests {
    let day = budapest(2026, 12, 14)
    func at(_ minute: Int) -> Date { day.addingTimeInterval(Double(minute) * 60) }
    func content(_ kind: HomeLogic.Card.Kind, now: Int, then: Lesson? = nil, room: String? = "121", substitute: String? = nil) -> NowContent {
        var l = lesson("l", day: day, from: 590, subject: "informatika", substitute: substitute)
        l.room = room
        return NowContent(HomeLogic.Card(kind: kind, lesson: l, then: then), now: at(now))
    }

    @Test("during a lesson: the minutes left lead, the room by its full name, the end")
    func lessonOn() {
        let c = content(.lesson, now: 600, substitute: "Fekete Lili")
        #expect(c.title == "Most" && c.subject == "Informatika" && c.room == "121-es terem")
        #expect(c.minutesLeft == 35 && c.minutes == 45 && c.passed == 10)
        #expect(c.start == "9:50" && c.end == "10:35-kor vége" && c.line == nil)
        #expect(c.substitute == "Helyettesít: Fekete Lili")
        #expect(content(.last, now: 600).title == "Most, utolsó óra")
    }

    @Test("before one: where and when lead, no countdown to its end")
    func before() {
        let b = content(.before, now: 570)
        #expect(b.title == "Következő óra" && b.minutesLeft == nil && b.line == "9:50–10:35 · 20 perc múlva")
        #expect(b.shortRoom == "121", "large, as the minutes are in a lesson")
        #expect(content(.gap, now: 582).title == "Szünet, még 8 perc" && content(.gap, now: 582).line == "9:50–10:35")
        #expect(content(.free, now: 545).title == "Lyukasóra, még 45 perc")
        #expect(content(.nextDay, now: -600).title == "Következő óra, hétfő" && content(.nextDay, now: -600).line == "Holnap · 9:50–10:35")
    }

    @Test("a room that is a word isn't set large, a missing one leaves nothing")
    func rooms() {
        #expect(content(.before, now: 570, room: "Tornaterem 1").shortRoom == nil && content(.before, now: 570, room: "Tornaterem 1").room == "Tornaterem 1")
        #expect(content(.before, now: 570, room: nil).room == nil && content(.before, now: 570, room: nil).shortRoom == nil)
    }

    @Test("the lesson after it: its name, when and where")
    func after() {
        var t = lesson("t", day: day, from: 645, subject: "testnevelés")
        t.room = "128"
        #expect(content(.lesson, now: 600, then: t).then == .init(subject: "Testnevelés", place: "10:45 · 128"))
        #expect(content(.lesson, now: 600).then == nil)
    }
}

@Suite("A lesson's time to scale")
struct RailTests {
    let day = budapest(2026, 12, 14)
    func rail(_ from: Int, _ minutes: Int = 45, next: Int?, now: Int) -> LessonContent.Rail {
        LessonContent.Rail(lesson("l", day: day, from: from, minutes: minutes), next: next.map { lesson("n", day: day, from: $0) }, now: day.addingTimeInterval(Double(now) * 60))
    }

    @Test("before, during and after it; the break to the next one; none after the last or into an overlapping one")
    func parts() {
        let before = rail(480, next: 535, now: 470), on = rail(480, next: 535, now: 490), pause = rail(480, next: 535, now: 529)
        #expect(before.minutes == 45 && before.passed == 0 && before.pause == 10 && before.pausePassed == 0)
        #expect(on.passed == 10 && on.pausePassed == 0)
        #expect(pause.passed == 45 && pause.pausePassed == 4)
        #expect(rail(480, next: 535, now: 900).pausePassed == 10)
        #expect(rail(480, next: nil, now: 900).pause == nil)
        #expect(rail(480, 90, next: 535, now: 490).pause == 0)
    }

    @Test("a break's own row counts to the lesson that is held, whatever is listed before it")
    func rest() {
        let first = lesson("a", day: day, from: 645), gone = lesson("b", day: day, from: 700, cancelled: true), next = lesson("c", day: day, from: 755)
        let r = LessonContent.Rail.rest(in: [first, gone, next], until: next, now: day.addingTimeInterval(695 * 60))
        #expect(r.map { ($0.pause ?? 0) - $0.pausePassed } == 60, "12:35, not the cancelled lesson's 11:40")
        #expect(LessonContent.Rail.rest(in: [next], until: next, now: day.addingTimeInterval(695 * 60)) == nil, "nothing before it")
    }
}
