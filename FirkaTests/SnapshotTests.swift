import Foundation
import Testing
@testable import Firka

/// Snapshot.keepLocalState (which copy stays when syncs overlap) and what an old cache is cleaned of.
@Suite("The saved snapshot: overlapping syncs, an old cache")
struct SnapshotTests {
    @Test("#13 a list that failed takes the newer saved sync's copy, not the one from when the download started")
    func failedPartFromNewerSave() throws {
        let start = Date().addingTimeInterval(-600)
        var base = Snapshot()
        base.updated = start
        base.absences = try absences(#"[{"Uid":"A1","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
        var saved = base
        saved.updated = start.addingTimeInterval(60)
        saved.absences = try absences(#"[{"Uid":"A2","Tantargy":\#(subjectJSON),"Datum":"2025-11-10T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
        var new = base
        new.updated = Date()
        new.failed = ["absences"]
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(new.absences.map(\.id) == ["A2"])
        var older = base
        older.updated = start.addingTimeInterval(-60)
        older.absences = []
        var again = base
        again.failed = ["absences"]
        again.keepLocalState(previous: base, saved: older, base: base)
        #expect(again.absences.map(\.id) == ["A1"], "an older file than the download's start isn't newer data")
    }

    @Test("a week kept into the file while a background sync downloaded stays; one only an older file has isn't downloaded")
    func weekKeptMeanwhile() {
        let monday = Date().startOfWeek, next = monday.adding(days: 7)
        var base = Snapshot()
        base.generation = 2
        base.updated = Date()
        base.syncedWeeks = [monday]
        var saved = base
        saved.lessons = [lesson("n1", day: next, from: 480)]
        saved.syncedWeeks = [monday, next]
        var new = base
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(new.lessons.map(\.id) == ["n1"] && new.syncedWeeks == [monday, next])
        saved.generation = 1
        var again = base
        again.keepLocalState(previous: base, saved: saved, base: base)
        #expect(again.lessons.isEmpty && again.syncedWeeks == [monday])
    }

    @Test("#46 #47 failed message sources, class averages and Neptun courses take a newer sync's copy, even in the same second")
    func refillEverythingThatFailed() throws {
        let t = Date(timeIntervalSince1970: 1_797_156_126.221)
        var base = Snapshot()
        base.generation = 1
        base.updated = t
        base.messageList = try inbox("[\(inboxJSON(1))]")
        base.messageSources = ["p"]
        base.classAverages = ["1,MAT": 3.5]
        base.courses = [Grade(id: "t2/s1", date: t, recorded: t, subject: Subject(id: "s1", raw: "Analízis"), kind: .other, value: .grade, number: nil)]
        var saved = base
        saved.generation = 2
        saved.updated = Date(timeIntervalSince1970: 1_797_156_126)  // the same second, as the file keeps it
        saved.messageList = try inbox("[\(inboxJSON(1)),\(inboxJSON(2))]")
        saved.classAverages = ["1,MAT": 3.9]
        saved.courses[0].number = 5
        saved.grades = saved.courses
        var new = base
        new.updated = Date(timeIntervalSince1970: 1_797_156_126.9)
        new.failed = ["messages.p", "classAverages", "courses"]
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(Set(new.messageList.map(\.id)) == ["p1", "p2"])
        #expect(new.classAverages == ["1,MAT": 3.9])
        #expect(new.courses.first?.number == 5 && new.grades.first?.number == 5)
        #expect(new.failed.isEmpty, "the newer copy downloaded them")
        #expect(new.generation == 3)
        // an older file (a save that failed since) is not newer data, whatever its time says
        var older = saved
        older.generation = 0
        older.updated = t.addingTimeInterval(60)
        var again = base
        again.failed = ["messages.p"]
        again.keepLocalState(previous: base, saved: older, base: base)
        #expect(again.messageList.map(\.id) == ["p1"])
    }

    @Test("#45 a cached absence with huge lateness is cleaned when read; sums can't trap for any input")
    func cachedLateness() throws {
        let monday = budapest(2026, 12, 7)
        func absence(_ id: String) -> Absence {
            Absence(id: id, subject: Subject(id: "m", raw: "matek"), date: monday, late: true, lateMinutes: 5_000_000_000_000_000_000, state: .excused)
        }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.absences = [absence("1"), absence("2")]
        let back = try reloaded(s)
        #expect(back.absences.allSatisfy { $0.late && $0.lateMinutes == nil }, "an impossible value isn't kept from an old cache")
        #expect(AbsenceStats(s.absences).lateMinutes >= 0, "models made directly: still no trap")
        #expect(StatsLogic.absenceSubjects(s.absences).allSatisfy { $0.stats.lateMinutes >= 0 })
        var ok = absence("3")
        ok.lateMinutes = 12
        #expect(AbsenceStats([ok]).lateMinutes == 12)
    }
}
