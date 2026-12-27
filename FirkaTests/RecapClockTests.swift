import Foundation
import Testing
@testable import Firka

/// The recap player's logic: what time, taps, holds, answers and leaving the app do to the story.
@Suite("Recap clock")
struct RecapClockTests {
    private let six = RecapClock.pageTime

    private func clock(_ pages: [RecapPage] = [.intro, .numbers, .guess, .summary], start: RecapPage = .intro,
                       autoplay: Bool = true) -> RecapClock {
        RecapClock(pages: pages, start: start, autoplay: autoplay)
    }

    @Test("opens at its start page, at the first one when the recap has no such page")
    func start() {
        #expect(clock(start: .guess).page == .guess)
        #expect(clock(start: .streak).page == .intro)
    }

    @Test("time fills the bar and goes on to the next page")
    func time() {
        var c = clock()
        #expect(c.running && c.progress == 0)
        c.pass(six / 2)
        #expect(c.index == 0 && c.progress == 0.5 && c.left == six / 2)
        c.pass(c.left)
        #expect(c.page == .numbers && c.elapsed == 0)
    }

    @Test("each page has its own time")
    func times() {
        var c = RecapClock(pages: [.intro, .duel, .summary], start: .intro, autoplay: true, times: [.duel: 17])
        #expect(c.left == six)
        c.pass(six)
        c.pass(16)
        #expect(c.page == .duel && c.running && c.left == 1)
        c.pass(1)
        #expect(c.page == .summary)
    }

    @Test("a page stays long enough to read all of it, slowly, with time for its picture", arguments: RecapPage.allCases)
    func reading(_ page: RecapPage) {
        let r = YearRecap.sample, time = RecapClock.time(page, r)
        var texts = [RecapCopy.story(page, r).spoken]
        if page == .guess { texts = (1...5).map { RecapCopy.story(page, r, guess: $0).spoken } }
        if page == .persona { texts = [r.persona.text] }
        for text in texts { #expect(time >= 4 + Double(text.split(separator: " ").count) / 2.5, "\(page): \(time) s for \(text)") }  // 150 words a minute
        #expect(time < 30)
    }

    @Test("the page of the growing number waits for it too, before its text can be read")
    func growing() {
        var few = YearRecap.sample
        few.gradeCount = 3
        #expect(RecapClock.time(.numbers, .sample) > RecapClock.time(.numbers, few) + 3)
    }

    @Test("more subjects on the report card and against the class: more time")
    func rows() {
        var r = YearRecap.sample
        let before = (RecapClock.time(.reportCard, r), RecapClock.time(.duel, r))
        r.reportCard += r.reportCard
        r.duel?.rows = []
        #expect(RecapClock.time(.reportCard, r) > before.0 + 2 && RecapClock.time(.duel, r) < before.1 - 2)
    }

    @Test("one large step goes on by one page only")
    func largeStep() {
        var c = clock()
        c.pass(100)
        #expect(c.index == 1 && c.elapsed == 0)
    }

    @Test("back from the first page starts it over")
    func first() {
        var c = clock()
        c.pass(2)
        let visit = c.visit
        c.back()
        #expect(c.index == 0 && c.elapsed == 0 && c.visit != visit, "a new visit: the page and its bar start again")
        c.next()
        c.back()
        #expect(c.page == .intro)
    }

    @Test("the last page stays, full, and a tap doesn't leave it")
    func last() {
        var c = clock(start: .summary)
        c.pass(100)
        #expect(c.page == .summary && c.progress == 1 && !c.running)
        let visit = c.visit
        c.next()
        #expect(c.page == .summary && c.progress == 1 && c.visit == visit)
        c.back()
        #expect(c.page == .guess && c.elapsed == 0)
    }

    @Test("as in any story: the left third and a swipe to the right go back, the rest and a swipe to the left go on")
    func backAndOn() {
        var c = clock(start: .numbers)
        c.tap(x: 100, width: 390)
        #expect(c.page == .intro)
        c.tap(x: 200, width: 390)
        #expect(c.page == .numbers)
        #expect(c.swipe(dx: 120, dy: 20) && c.page == .intro)
        #expect(c.swipe(dx: -120, dy: 20) && c.page == .numbers)
        #expect(!c.swipe(dx: 40, dy: 0) && !c.swipe(dx: 100, dy: 120) && c.page == .numbers, "too short, or downwards")
    }

    @Test("a hold keeps the elapsed time")
    func hold() {
        var c = clock()
        c.pass(2)
        c.pause(.held)
        #expect(!c.running)
        c.pass(100)
        #expect(c.page == .intro && c.elapsed == 2)
        c.resume(.held)
        #expect(c.running && c.elapsed == 2)
        c.pass(six - 2)
        #expect(c.page == .numbers)
    }

    @Test("with two reasons to pause, the end of one isn't enough")
    func twoPauses() {
        var c = clock()
        c.pause(.held)
        c.pause(.background)
        c.pause(.background)
        c.resume(.held)
        #expect(!c.running)
        c.resume(.background)
        #expect(c.running)
        c.pause(.covered)
        #expect(!c.running)
        c.resume(.covered)
        #expect(c.running)
    }

    @Test("a page that asks waits, then goes on a while after the answer", arguments: [RecapPage.guess, .persona])
    func asks(_ page: RecapPage) {
        var c = clock([.intro, page, .summary], start: page)
        c.pass(1000)
        #expect(c.page == page && c.progress == 0 && !c.running && c.waiting)
        c.answer()
        #expect(c.running && !c.waiting && c.left == six)
        c.pass(six)
        #expect(c.page == .summary)
    }

    @Test("a second answer, or one on a page that doesn't ask, changes nothing")
    func twice() {
        var c = clock(start: .guess)
        c.answer()
        c.pass(1)
        let same = c
        c.answer()
        #expect(c == same)
        var intro = clock()
        intro.pass(2)
        intro.answer()
        #expect(intro.elapsed == 2 && intro.left == six - 2)
    }

    @Test("a tap goes on without an answer, and the page asks again; once answered it stays answered, until the story starts over")
    func unanswered() {
        var c = clock(start: .guess)
        c.next()
        #expect(c.page == .summary)
        c.back()
        #expect(c.waiting)
        c.answer()
        c.next()
        c.back()
        #expect(c.answered && c.running && c.left == six, "as it was left")
        c.again()
        #expect(c.answers.isEmpty)
    }

    @Test("again starts from the first page, a pause that is still on stays")
    func again() {
        var c = clock(start: .summary)
        c.pass(100)
        c.pause(.covered)
        c.again()
        #expect(c.page == .intro && c.elapsed == 0 && !c.running)
        c.resume(.covered)
        #expect(c.running)
    }

    @Test("without autoplay time does nothing, taps still do")
    func manual() {
        var c = clock(autoplay: false)
        c.pass(100)
        #expect(c.page == .intro && c.elapsed == 0 && !c.running)
        c.next()
        #expect(c.page == .numbers)
        c.autoplay = true
        c.pass(2)
        c.autoplay = false
        c.pass(100)
        #expect(c.page == .numbers && c.elapsed == 2, "switched off while open: it stays where it was")
    }

    @Test("VoiceOver, Reduce Motion and FIRKA_RECAP_STILL each switch autoplay off", arguments: [
        (false, false, false, false, true), (true, false, false, false, false), (false, true, false, false, false), (false, false, true, false, false),
        (false, false, false, true, false),
    ])
    func autoplay(_ voiceOver: Bool, _ reduceMotion: Bool, _ still: Bool, _ largeText: Bool, _ plays: Bool) {
        #expect(RecapClock.autoplays(voiceOver: voiceOver, reduceMotion: reduceMotion, still: still, largeText: largeText) == plays)
    }

    @Test("the pages that are always there run through to the summary, stopping at the persona")
    func thinYear() {
        let pages: [RecapPage] = [.intro, .numbers, .missed, .reportCard, .persona, .summary]
        var c = clock(pages)
        for _ in 1...10 { c.pass(six) }
        #expect(c.page == .persona && c.waiting)
        c.answer()
        for _ in 1...10 { c.pass(six) }
        #expect(c.page == .summary && c.progress == 1)
    }

    @Test("the left third goes back, the rest goes on")
    func tap() {
        var c = clock(start: .numbers)
        c.tap(x: 99, width: 300)
        #expect(c.page == .intro)
        c.tap(x: 101, width: 300)
        #expect(c.page == .numbers)
        c.tap(x: 299, width: 300)
        #expect(c.page == .guess)
    }

    @Test("only a clear swipe down on a page at its top closes", arguments: [
        (0.0, 150.0, true, true),
        (60.0, 150.0, true, true),
        (0.0, 150.0, false, false),  // the page is scrolled: that scrolls it back
        (0.0, 60.0, true, false),    // too short
        (0.0, -150.0, true, false),  // upwards
        (130.0, 150.0, true, false), // sideways as much as down
    ])
    func swipe(_ dx: Double, _ dy: Double, _ atTop: Bool, _ closes: Bool) {
        #expect(RecapClock.closes(dx: dx, dy: dy, atTop: atTop) == closes)
    }
}
