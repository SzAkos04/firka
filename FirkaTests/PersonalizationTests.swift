import Foundation
import SwiftUI
import Testing
@testable import Firka

/// Személyre szabás: defaults as before, safe decoding, migration, resets that touch nothing else, per-account colours,
/// and the privacy masks. Each test has its own UserDefaults suite (no shared state).
@Suite("Personalization")
struct PersonalizationTests {
    func fresh() -> UserDefaults {
        let name = "personalization-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test("every default is the app as it was")
    func defaults() {
        let p = Personalization(defaults: fresh())
        #expect(p.appearance == .system && p.accent == .original)
        #expect(p.home == .standard)
        #expect(p.home.order == [.now, .surprise, .today, .tests, .homework, .grades, .messages, .absences])
        #expect(p.home.visible(university: false) == [.now, .surprise, .today, .tests, .homework, .grades], "the two new ones start hidden")
        #expect([HomeSection.tests, .homework, .grades].allSatisfy { p.home.limit($0) == 5 }, "the old previews were five")
        #expect(p.collapseFinished, "Package 2: finished lessons fold away by default")
        #expect(!p.hideWidgetSubject && !p.hideWidgetRoom && !p.hideLiveDetails)
    }

    @Test("a saved layout is made safe: unknown ids, repeats, bad limits")
    func layoutDecoding() throws {
        let json = #"{"order":["grades","bogus","now","grades","today"],"hidden":["today","nope"],"limits":{"grades":10,"tests":7,"now":3,"x":5}}"#
        let l = HomeLayout.decode(Data(json.utf8))
        #expect(l.order.count == HomeSection.allCases.count && Set(l.order) == Set(HomeSection.allCases), "every section once")
        #expect(l.order.filter { [.grades, .now, .today].contains($0) } == [.grades, .now, .today], "the saved order kept")
        #expect(l.order.first == .grades)
        #expect(l.hidden.contains(.today) && !l.hidden.contains(.grades))
        #expect(l.limit(.grades) == 10 && l.limit(.tests) == 5 && l.limits[.now] == nil, "7 isn't a choice; Now has no list")
        #expect(HomeLayout.decode(Data("garbage".utf8)) == .standard)
        #expect(HomeLayout.decode(nil) == .standard)
        #expect(HomeLayout.decode(Data(#"{"order":42}"#.utf8)) == .standard, "a wrong type is no layout")
    }

    @Test("a section added by a later version lands at its default place, with its default visibility")
    func layoutMigration() {
        // saved by a version that had no messages/absences sections, with grades moved up and homework hidden
        let old = #"{"order":["now","grades","surprise","today","tests","homework"],"hidden":["homework"]}"#
        let l = HomeLayout.decode(Data(old.utf8))
        #expect(l.order == [.now, .grades, .messages, .absences, .surprise, .today, .tests, .homework], "after the section before it by default")
        #expect(l.hidden == [.homework, .messages, .absences], "new ones hidden as by default; the saved choice kept")
        #expect(l.visible(university: false) == [.now, .grades, .surprise, .today, .tests])
    }

    @Test("Neptun accounts never get KRÉTA-only sections")
    func neptunSections() {
        var l = HomeLayout.standard
        l.hidden = []
        #expect(l.visible(university: true) == [.now, .surprise, .today, .grades, .messages])
        #expect(l.visible(university: false).count == HomeSection.allCases.count)
    }

    @Test("#105 moving a section: first and last places, hidden ones and preview lengths kept")
    func moveSection() {
        var l = HomeLayout.standard
        l.hidden = [.messages, .absences]
        l.limits = [.tests: 3]
        let all = HomeSection.allCases  // now, surprise, today, tests, homework, grades, messages, absences
        #expect(l.listed(university: false) == all)
        l.move(.grades, to: 0, university: false)
        #expect(l.order == [.grades, .now, .surprise, .today, .tests, .homework, .messages, .absences])
        l.move(.grades, to: 7, university: false)
        #expect(l.order == [.now, .surprise, .today, .tests, .homework, .messages, .absences, .grades])
        l.move(.messages, to: 1, university: false)  // a hidden one moves like any other
        #expect(l.order == [.now, .messages, .surprise, .today, .tests, .homework, .absences, .grades])
        l.move(.now, to: 99, university: false)      // past the end: last
        #expect(l.order.last == .now)
        l.move(.now, to: -3, university: false)      // before the start: first
        #expect(l.order.first == .now)
        #expect(l.hidden == [.messages, .absences] && l.limits == [.tests: 3])
    }

    @Test("#105 a Neptun list leaves out the KRÉTA-only sections, which keep their places in the full order")
    func moveSectionNeptun() {
        var l = HomeLayout.standard
        #expect(l.listed(university: true) == [.now, .surprise, .today, .grades, .messages])
        l.move(.messages, to: 0, university: true)
        #expect(l.listed(university: true) == [.messages, .now, .surprise, .today, .grades])
        #expect(l.order == [.messages, .now, .surprise, .tests, .homework, .today, .grades, .absences])
    }

    @Test("#105 a dragged row takes a neighbour's place once its leading edge passes that row's middle; any direction, any height")
    func dragDestination() {
        let h: [CGFloat] = [50, 50, 50, 50, 50]
        #expect(Reorder.destination(from: 2, dy: 0, heights: h) == 2, "let go at once: where it was")
        #expect(Reorder.destination(from: 2, dy: 24, heights: h) == 2, "not yet past the next middle")
        #expect(Reorder.destination(from: 2, dy: 26, heights: h) == 3)
        #expect(Reorder.destination(from: 2, dy: 101, heights: h) == 4)
        #expect(Reorder.destination(from: 2, dy: -76, heights: h) == 0)
        #expect(Reorder.destination(from: 2, dy: 500, heights: h) == 4, "past the end: last")
        #expect(Reorder.destination(from: 2, dy: -500, heights: h) == 0, "past the start: first")
        // down, then back up past where it began: only where the finger is now counts
        #expect(Reorder.destination(from: 2, dy: 90, heights: h) == 4)
        #expect(Reorder.destination(from: 2, dy: -30, heights: h) == 1)
        // a taller neighbour (large text): its own middle decides
        let tall: [CGFloat] = [50, 120, 50]
        #expect(Reorder.destination(from: 0, dy: 59, heights: tall) == 0)
        #expect(Reorder.destination(from: 0, dy: 61, heights: tall) == 1)
        #expect(Reorder.destination(from: 2, dy: -59, heights: tall) == 2)
        #expect(Reorder.destination(from: 2, dy: -61, heights: tall) == 1)
        #expect(Reorder.destination(from: 0, dy: 10, heights: []) == 0, "nothing measured yet: stays")
        // #111 rows not measured yet (zero): the row stays where it is, never jumps to an end
        let unmeasured = [CGFloat](repeating: 0, count: 8)
        #expect(Reorder.destination(from: 0, dy: 1, heights: unmeasured) == 0)
        #expect(Reorder.destination(from: 7, dy: -1, heights: unmeasured) == 7)
        #expect(Reorder.destination(from: 0, dy: 30, heights: [52, 0, 52, 52, 52, 52, 52, 52]) == 0, "one row still unmeasured")
        #expect(Reorder.destination(from: 0, dy: 30, heights: [52, .infinity, 52]) == 0)
    }

    @Test("#105 while dragging: the row follows the finger, the ones it passed make room by its height")
    func dragOffsets() {
        let h: [CGFloat] = [40, 60, 40, 40]
        // row 1 (60 tall) dragged down past rows 2 and 3
        #expect(Reorder.offset(of: 1, from: 1, to: 3, dy: 85, heights: h) == 85)
        #expect(Reorder.offset(of: 0, from: 1, to: 3, dy: 85, heights: h) == 0)
        #expect(Reorder.offset(of: 2, from: 1, to: 3, dy: 85, heights: h) == -60)
        #expect(Reorder.offset(of: 3, from: 1, to: 3, dy: 85, heights: h) == -60)
        // row 3 dragged up past rows 2 and 1
        #expect(Reorder.offset(of: 1, from: 3, to: 1, dy: -80, heights: h) == 40)
        #expect(Reorder.offset(of: 2, from: 3, to: 1, dy: -80, heights: h) == 40)
        #expect(Reorder.offset(of: 0, from: 3, to: 1, dy: -80, heights: h) == 0)
    }

    @Test("settings survive a relaunch; corrupted values fall back to the defaults")
    func persistence() {
        let d = fresh()
        let p = Personalization(defaults: d)
        p.appearance = .dark; p.accent = .custom; p.customAccent = 0xE0457B
        p.home.hidden.insert(.today); p.home.limits[.grades] = 10
        p.collapseFinished = false
        let again = Personalization(defaults: d)
        #expect(again.appearance == .dark && again.accent == .custom && again.customAccent == 0xE0457B)
        #expect(again.home == p.home && !again.collapseFinished)

        d.set("neon", forKey: Pref.accent); d.set(7, forKey: Pref.appearance); d.set(Data([0xFF]), forKey: Pref.homeLayout)
        d.set("yes", forKey: Pref.homeCollapseFinished)
        let broken = Personalization(defaults: d)
        #expect(broken.accent == .original && broken.appearance == .system && broken.home == .standard && broken.collapseFinished)
    }

    @Test("reset touches these settings only")
    func resetIsolation() {
        let d = fresh()
        let others: [String: Any] = [Pref.renameSubjects: ["matematika": "Matek"], Pref.hiddenLessons: Data([1, 2]),
                                     Pref.rounding(2): 0.6, Pref.calendarSync: true, Pref.seenGrades: ["g1"], Pref.account: "acc",
                                     Pref.surpriseGrades: false, "notifyGrades": false, Pref.liveActivity: false]
        for (k, v) in others { d.set(v, forKey: k) }
        d.set(true, forKey: Pref.privacyWidgetRoom)  // an older version's hide (#129)
        let p = Personalization(defaults: d)
        p.accent = .custom; p.home.hidden = []; p.collapseFinished = false
        p.resetAll()
        #expect(p.accent == .original && p.home == .standard && !p.hideWidgetRoom && p.collapseFinished)
        #expect(Personalization(defaults: d).accent == .original, "saved too")
        #expect(d.dictionary(forKey: Pref.renameSubjects) as? [String: String] == ["matematika": "Matek"])
        #expect(d.data(forKey: Pref.hiddenLessons) == Data([1, 2]) && d.double(forKey: Pref.rounding(2)) == 0.6)
        #expect(d.bool(forKey: Pref.calendarSync) && d.stringArray(forKey: Pref.seenGrades) == ["g1"] && d.string(forKey: Pref.account) == "acc")
        #expect(d.object(forKey: Pref.surpriseGrades) as? Bool == false && d.object(forKey: "notifyGrades") as? Bool == false)
        #expect(d.object(forKey: Pref.liveActivity) as? Bool == false)
    }

    @Test("section resets reset their own section")
    func sectionResets() {
        let p = Personalization(defaults: fresh())
        p.accent = .custom; p.home.hidden = []; p.collapseFinished = false
        p.resetHome()
        #expect(p.home == .standard && p.accent == .custom && !p.collapseFinished, "Kezdőlap szakaszai: its own three only")
        p.resetAppearance()
        #expect(p.accent == .original)
    }

    @Test("#128 a lesson read aloud always says its room when it has one; without one, no empty 'terem'")
    func spokenRoom() {
        var l = lesson("l", day: ScreenLogicTests.examDay, from: 645, number: 4, substitute: "Kiss Anna")
        l.room = "21"
        #expect(l.spoken.contains("terem: 21") && l.spoken.contains("Matematika") && l.spoken.contains("Helyettesítés"))
        l.room = nil
        #expect(!l.spoken.contains("terem") && !l.spoken.contains(", ,") && l.spoken.contains("10:45"))
    }

    @Test("#128 an older version's Hétvégék, teacher and room choices are ignored; nothing else is reset")
    func obsoleteTimetableChoices() {
        let d = fresh()
        d.set(true, forKey: "timetableWeekends"); d.set(false, forKey: "timetableTeacher"); d.set(false, forKey: "timetableRoom")
        d.set("custom", forKey: Pref.accent)
        let p = Personalization(defaults: d)
        #expect(p.accent == .custom && p.home == .standard)
        let week = budapest(2026, 12, 14)
        #expect(TimetableNav.days(week: week, lessonDays: []).count == 5, "a free weekend stays out, whatever was saved")
    }

    @Test("#129 a hide chosen in an older version stays on, with no switch for it, until the reset ends it")
    func legacyPrivacy() {
        let d = fresh()
        d.set(true, forKey: Pref.privacyWidgetSubject); d.set(true, forKey: Pref.privacyLive)
        let p = Personalization(defaults: d)
        #expect(p.hideWidgetSubject && p.hideLiveDetails && !p.hideWidgetRoom, "never shown again unasked")
        #expect(!Personalization(defaults: fresh()).hideWidgetSubject, "a new installation: the normal widget")
        p.resetAll()
        #expect(!p.hideWidgetSubject && !p.hideLiveDetails)
        #expect(d.object(forKey: Pref.privacyWidgetSubject) == nil && d.object(forKey: Pref.privacyLive) == nil, "gone for good")
        #expect(!Personalization(defaults: d).hideWidgetSubject)
    }

    @Test("#131 the reset's confirmation names what an older version's hides will show again, only those; otherwise the short text")
    func resetMessage() {
        let plain = "A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak."
        func message(_ keys: [String]) -> String {
            let d = fresh()
            keys.forEach { d.set(true, forKey: $0) }
            return Personalization(defaults: d).resetMessage
        }
        #expect(message([]) == plain, "an ordinary installation")
        #expect(message([Pref.privacyWidgetSubject]) == plain + " A widgeteken újra látszik a tantárgy.")
        #expect(message([Pref.privacyWidgetRoom]) == plain + " A widgeteken újra látszik a terem.")
        #expect(message([Pref.privacyWidgetSubject, Pref.privacyWidgetRoom]) == plain + " A widgeteken újra látszik a tantárgy és a terem.")
        #expect(message([Pref.privacyLive]) == plain + " Az Élő tevékenységben újra látszanak az óra részletei.")
        #expect(message([Pref.privacyWidgetRoom, Pref.privacyLive])
                == plain + " A widgeteken újra látszik a terem. Az Élő tevékenységben újra látszanak az óra részletei.")
        let d = fresh()
        d.set(false, forKey: Pref.privacyLive)
        #expect(Personalization(defaults: d).resetMessage == plain, "an older version's switch left off hid nothing")
        // Mégse calls nothing: the flags stay, saved; Visszaállítás ends them and the text is the short one again
        d.set(true, forKey: Pref.privacyWidgetRoom)
        let kept = Personalization(defaults: d)
        #expect(Personalization(defaults: d).hideWidgetRoom && kept.resetMessage != plain)
        kept.resetAll()
        #expect(kept.resetMessage == plain && Personalization(defaults: d).resetMessage == plain)
    }

    @Test("#102 the widget file: replaced when it can be; on a failed write the old one goes, never kept unmasked")
    func widgetWrite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("widget.json"), other = dir.appendingPathComponent("cache.json")
        try Data("Matematika · 21".utf8).write(to: file)
        try Data("keep".utf8).write(to: other)
        let masked = Data("Óra".utf8)

        #expect(Snapshot.writeWidget(masked, to: file) == .written)
        #expect(try Data(contentsOf: file) == masked)

        try Data("Matematika · 21".utf8).write(to: file)
        struct Full: Error {}
        let failing: (Data, URL) throws -> Void = { _, _ in throw Full() }
        #expect(Snapshot.writeWidget(masked, to: file, write: failing) == .removed, "the stale details go")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: other) == Data("keep".utf8), "nothing else is touched")
        #expect(Snapshot.writeWidget(nil, to: file) == .removed, "nothing to write (encoding failed): the old file goes too")

        try Data("Matematika · 21".utf8).write(to: file)
        #expect(Snapshot.writeWidget(masked, to: file, write: failing, remove: { _ in throw Full() }) == .failed, "said, not hidden")
        #expect(Snapshot.writeWidget(masked, to: file) == .written, "the next good write recovers")
    }

    @Test("#118 a density saved by an older version is ignored: the one layout, every other setting kept")
    func obsoleteDensity() {
        let d = fresh()
        d.set("compact", forKey: "density")
        d.set("custom", forKey: Pref.accent)
        let p = Personalization(defaults: d)
        #expect(p.accent == .custom && p.home == .standard)
    }

    @Test("#119 the accent is Firka green or the student's own colour; an older version's preset is kept as that colour",
          arguments: [("green", AccentMode.original, nil), ("purple", .custom, 0x7440CC), ("teal", .custom, 0x00727A),
                      ("graphite", .custom, 0x4A4A4F), ("neon", .original, nil)] as [(String, AccentMode, UInt32?)])
    func accentMigration(_ saved: String, _ mode: AccentMode, _ rgb: UInt32?) {
        let d = fresh()
        d.set(saved, forKey: Pref.accent)
        let p = Personalization(defaults: d)
        #expect(p.accent == mode)
        if let rgb { #expect(p.customAccent == rgb) }
        #expect(Personalization(defaults: d).accent == mode, "saved in the new form")
    }

    @Test("#119 the custom colour: green until one is picked, remembered when Eredeti is chosen, reset with the appearance")
    func customAccent() {
        let d = fresh()
        let p = Personalization(defaults: d)
        #expect(p.customAccent == 0x3A7A0C, "Egyéni starts as Firka green: choosing it changes nothing until a colour is picked")
        p.accent = .custom; p.customAccent = 0xFFD60A
        p.accent = .original
        #expect(Personalization(defaults: d).customAccent == 0xFFD60A, "kept for the next time Egyéni is chosen")
        p.resetAppearance()
        #expect(p.accent == .original && p.customAccent == 0x3A7A0C)
        // a colour from the system picker, back as the RGB saved (display P3 and extended values clamped to sRGB)
        #expect(AccentColor.rgb(Color(hex: 0x1D2B64)) == 0x1D2B64)
        #expect(AccentColor.rgb(Color(.displayP3, red: 1, green: 0, blue: 0)) == 0xFF0000)
    }

    @Test("Home's absence summary: the kinds there are, in words")
    func absenceSummary() {
        var s = AbsenceStats([])
        #expect(AbsenceStats.summary(s) == "Nincs hiányzásod")
        (s.justified, s.pending, s.lateMinutes, s.lates) = (3, 2, 15, 2)
        #expect(AbsenceStats.summary(s) == "3 igazolt óra · 2 igazolandó óra · 2 késés (15 perc)", "#169 lessons, and lateness apart")
        (s.unknownLates, s.pendingLates) = (1, 1)
        #expect(AbsenceStats.summary(s) == "3 igazolt óra · 2 igazolandó óra · 2 késés (legalább 15 perc), ebből 1 igazolandó", "#170")
    }

    // MARK: Privacy

    @Test("widget and Live Activity masks: the subject becomes Óra, the room goes, the rest stays")
    func lessonMask() {
        let l = WidgetLesson(subject: "Matematika", room: "21", start: .now, end: .now.addingTimeInterval(2700), number: 4, cancelled: true, substituted: true)
        #expect(l.masked(subject: false, room: false) == l)
        let both = l.masked(subject: true, room: true)
        #expect(both.subject == "Óra" && both.room == nil)
        #expect(both.start == l.start && both.end == l.end && both.number == 4 && both.cancelled && both.substituted, "times and state stay")
        #expect(l.masked(subject: false, room: true).subject == "Matematika")
    }
}

extension Global {
    /// What a background sync posts: Meglepetésjegyek alone decides a grade notification's content; no other setting
    /// (an old notification-privacy switch included) turns it into a placeholder.
    @MainActor @Suite("Personalization: notifications", .serialized)
    final class PersonalizationNotifications {
        func snapshot(_ g: [Grade]) -> Snapshot {
            var s = Snapshot()
            s.studentName = "Nagy László"
            s.grades = g
            s.messageSources = ["n", "f", "p"]
            s.updated = Date()
            return s
        }

        @Test("grade notifications as posted: surprise on hides the value, off shows it; corrections alike")
        func postedGradeContent() throws {
            let surpriseWas = UserDefaults.standard.object(forKey: Pref.surpriseGrades), sentWas = Notifier.sent
            defer { UserDefaults.standard.set(surpriseWas, forKey: Pref.surpriseGrades); Notifier.sent = sentWas }
            // an earlier build's notification-privacy switch, still saved: nothing reads it any more
            let legacyWas = UserDefaults.standard.object(forKey: "privacyNotifications")
            UserDefaults.standard.set(true, forKey: "privacyNotifications")
            defer { UserDefaults.standard.set(legacyWas, forKey: "privacyNotifications") }
            let old = snapshot(try grades(gradeJSON("a", 3, 100)))
            let new = snapshot(try grades(gradeJSON("a", 4, 100), gradeJSON("b", 5, 100)))
            func posted(surprise: Bool) -> [[String]] {
                UserDefaults.standard.set(surprise, forKey: Pref.surpriseGrades)
                Notifier.sent = []
                Notifier.post(old: old, new: new, server: false)
                return Notifier.sent.map { [$0.title] + $0.lines }
            }
            #expect(posted(surprise: true) == [["Új jegy érkezett", "Matematika: új jegy"], ["Módosult egy jegy", "Matematika: módosult"]])
            #expect(posted(surprise: false) == [["Új jegy érkezett", "Matematika: 5"], ["Módosult egy jegy", "Matematika: 3 → 4"]])
        }
    }
}
