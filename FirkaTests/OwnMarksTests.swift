import Foundation
import Testing
@testable import Firka

extension Global {
    /// What the student marks on this phone: kept over a restart, never handed to another account.
    @MainActor @Suite("Own marks: goals, ticked homework, the opened recap", .serialized)
    final class OwnMarksTests {
        private let state = SavedAppState()
        init() { OwnMarks.shared.clear() }
        deinit { OwnMarks.shared.clear() }

        private func mark() {
            OwnMarks.shared.goals = ["mat": .grade(5), "tor": .average(4.25)]
            OwnMarks.shared.doneHomework = ["h1", "h2"]
            OwnMarks.shared.recapOpened = "2026/27"
        }

        @Test("a restart reads back what was marked")
        func restart() {
            mark()
            let later = OwnMarks()
            #expect(later.goals == ["mat": .grade(5), "tor": .average(4.25)])
            #expect(later.doneHomework == ["h1", "h2"] && later.recapOpened == "2026/27")
        }

        @Test("nothing marked, or a save that can't be read: empty, not a crash")
        func unreadable() {
            for key in [Pref.goals, Pref.doneHomework, Pref.recapOpened] { UserDefaults.standard.set(Data("nem json".utf8), forKey: key) }
            let marks = OwnMarks()
            #expect(marks.goals.isEmpty && marks.doneHomework.isEmpty && marks.recapOpened == nil)
        }

        @Test("homework is done when KRÉTA says so or the student ticked it; KRÉTA's word comes first")
        func homeworkState() {
            let hw = { (uid: String, solved: Bool?) in
                Homework(id: uid, subject: Subject(id: "s", raw: "matematika"), given: .now, due: .now, done: solved)
            }
            OwnMarks.shared.doneHomework = ["ticked"]
            for (solved, plain) in [(nil, nil), (false, nil), (true, "Megoldva")] as [(Bool?, String?)] {
                #expect(OwnMarks.shared.homeworkState(hw("other", solved)) == plain)
                #expect(OwnMarks.shared.isDone(hw("other", solved)) == (plain != nil))
                #expect(OwnMarks.shared.homeworkState(hw("ticked", solved)) == (plain ?? "Kész"))
                #expect(OwnMarks.shared.isDone(hw("ticked", solved)))
            }
            OwnMarks.shared.toggleHomework("ticked")
            OwnMarks.shared.toggleHomework("new")
            #expect(OwnMarks.shared.doneHomework == ["new"] && OwnMarks().doneHomework == ["new"])
        }

        @Test("a tick goes with its homework after a sync that downloaded the list; a failed download drops nothing")
        func oldTicks() async {
            var fake = FakeKreta()
            fake.fail = ["HaziFeladatok"]
            let s = store(cache: nil, fake)
            OwnMarks.shared.doneHomework = ["h1", "gone"]
            await s.refresh()
            #expect(s.data.failed.contains("homework") && OwnMarks.shared.doneHomework == ["h1", "gone"])
            Stub.start { r in FakeKreta.name(r) == "HaziFeladatok" ? .init(body: "[\(homeworkRow)]") : FakeKreta().reply(r) }
            await s.refresh()
            #expect(OwnMarks.shared.doneHomework == ["h1"] && OwnMarks().doneHomework == ["h1"])
        }

        @Test("KRÉTA's empty answer where there was homework proves nothing: the ticks are there when the list is back")
        func ticksOverAnEmptyAnswer() async {
            let s = store(cache: nil, FakeKreta())
            func sync(_ rows: String) async {
                Stub.start { r in FakeKreta.name(r) == "HaziFeladatok" ? .init(body: "[\(rows)]") : FakeKreta().reply(r) }
                await s.refresh()
            }
            await sync(homeworkRow)
            OwnMarks.shared.doneHomework = ["h1"]
            await sync("")
            #expect(s.data.homework.isEmpty && OwnMarks.shared.doneHomework == ["h1"])
            await sync(homeworkRow)
            #expect(OwnMarks.shared.doneHomework == ["h1"] && OwnMarks.shared.isDone(s.data.homework[0]))
        }

        @Test("…also when the sync before it couldn't be saved, so the file knows nothing of that homework")
        func ticksOverAnEmptyAnswerAfterAFailedSave() async throws {
            let s = store(cache: nil, FakeKreta())
            func sync(_ rows: String) async {
                Stub.start { r in FakeKreta.name(r) == "HaziFeladatok" ? .init(body: "[\(rows)]") : FakeKreta().reply(r) }
                await s.refresh()
            }
            await sync("")
            TestFault.cacheWrites = true
            defer { TestFault.cacheWrites = false }
            await sync(homeworkRow)
            OwnMarks.shared.doneHomework = ["h1", "regi"]
            TestFault.cacheWrites = false
            await sync("")
            await sync(homeworkRow)
            #expect(try OwnMarks.shared.isDone(s.data.homework.at(0)))
            #expect(OwnMarks.shared.doneHomework == ["h1"], "a list that has homework in it still drops the ones gone")
        }

        @Test("another student's login starts without them, the first one's wait; the same student's login again keeps them; logout clears them")
        func accounts() async {
            var fake = FakeKreta()
            fake.fail = ["HaziFeladatok"]  // no list: the sync itself drops no tick
            let s = store(cache: nil, fake)
            await s.signedIn(testToken(user: "elso"))
            mark()
            await s.signedIn(testToken(user: "elso"))
            #expect(OwnMarks.shared.goals.count == 2 && OwnMarks.shared.doneHomework.count == 2, "an expired login renewed")
            await s.signedIn(testToken(user: "masik"))
            #expect(OwnMarks.shared.goals.isEmpty && OwnMarks.shared.doneHomework.isEmpty && OwnMarks.shared.recapOpened == nil)
            OwnMarks.shared.goals = ["mat": .grade(2)]
            #expect(s.logout())
            #expect(OwnMarks.shared.goals.count == 2 && OwnMarks.shared.recapOpened == "2026/27", "the first student is back")
            #expect(s.logout() && s.logout() && !s.loggedIn, "and the one the store began with, who marked nothing")
            #expect(OwnMarks.shared.goals.isEmpty && OwnMarks.shared.doneHomework.isEmpty && OwnMarks.shared.recapOpened == nil)
            #expect(OwnMarks().goals.isEmpty, "on the disk too")
        }
    }
}

/// What the recap's packages build on.
@Suite("Recap contracts")
struct RecapContractTests {
    @Test("the sample has data for every page, so each can be drawn before the numbers are counted")
    func sample() {
        let r = YearRecap.sample
        #expect(r.streak != nil && r.comeback != nil && r.rhythm != nil && r.pressure != nil && r.duel != nil && r.nemesis != nil)
        #expect(r.top.count == 5 && r.counts.count == 5 && r.counts.reduce(0, +) == r.gradeCount)
        #expect(r.top.map(\.average) == r.top.map(\.average).sorted(by: >) && !r.reportCard.isEmpty)
    }

    @Test("FIRKA_DEMO=yearEnd: every subject has its final grade, the half-year ones stay, and no grade comes after them")
    func yearEndDemo() throws {
        let s = Snapshot.yearEndDemo
        let marked = Set(s.grades.filter { $0.isMidYear && $0.isWeighted }.map(\.subject.id))
        let finals = s.grades.filter { $0.kind == .yearEnd }
        #expect(Set(finals.map(\.subject.id)) == marked && finals.count == marked.count)
        #expect(s.grades.contains { $0.kind == .halfYear })
        let last = try #require(finals.map(\.date).min())
        #expect(s.grades.allSatisfy { $0.kind == .yearEnd || $0.date < last })
        #expect(Set(s.grades.map(\.id)).count == s.grades.count)
    }
}
