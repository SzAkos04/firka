import SwiftUI

// MARK: - Detail screens

struct LessonDetail: View {
    let lesson: Lesson
    @Environment(AppStore.self) private var store

    /// Beside its row, which says when, where and who: only what it doesn't.
    @Environment(\.besideRow) private var brief

    var body: some View {
        let week = store.cachedLessons(week: self.lesson.start.startOfWeek)
        let lesson = self.lesson.latest(in: week)
        let state = lesson.shownState(at: HomeLogic.now(Date()))
        // by the rule the lists use, against its week as known (hidden lessons too)
        let test = lesson.announcedTest(in: store.data.tests, lessons: week)
        let hw = lesson.homeworkID.flatMap { id in store.data.homework.first { $0.id == id } }
        let topic = lesson.topic.flatMap { $0.isEmpty ? nil : $0 }
        ThemeList {
            if !brief {
                Section {
                    if lesson.cancelled {
                        Label("Elmarad", systemImage: "xmark.circle").fontWeight(.semibold).foregroundStyle(Color.cancelled)
                            .accessibilityIdentifier("lessonCancelled")
                    }
                    LabeledContent("Időpont", value: "\(lesson.start.hu("MMMMd EEEE")) \(lesson.span)")
                    if let n = lesson.number { LabeledContent("Óraszám", value: "\(n).") }
                    if let r = lesson.room?.knownRoom { LabeledContent("Terem", value: r) }
                    if let t = lesson.teacher { LabeledContent("Tanár", value: t.renamedTeacher) }
                    if let s = lesson.substitute { LabeledContent("Helyettes", value: s.renamedTeacher, color: .substituted) }
                    // KRÉTA's "Elmaradt" is the first row
                    if !lesson.cancelled, let state { LabeledContent("Állapot", value: state) }
                    if let p = lesson.attendance { LabeledContent("Jelenlét", value: p) }
                }
            } else if topic == nil, test == nil, hw == nil, !lesson.isEvent {
                Section { Text("Ehhez az órához nincs téma, számonkérés vagy házi feladat.").foregroundStyle(.second) }
            }
            about(topic, test, hw)
            if brief, state != nil || lesson.attendance != nil || lesson.substitute != nil && lesson.teacher != nil {
                Section {
                    if lesson.substitute != nil, let t = lesson.teacher { LabeledContent("Tanár", value: t.renamedTeacher) }
                    if let state { LabeledContent("Állapot", value: state) }
                    if let p = lesson.attendance { LabeledContent("Jelenlét", value: p) }
                } header: { GroupGap() }
            }
            hiding(lesson)
        }
        .fullTitle(lesson.title)
    }

    @ViewBuilder private func about(_ topic: String?, _ test: AnnouncedTest?, _ hw: Homework?) -> some View {
        if let topic { Section("Téma") { Text(topic) } }
        if let test {
            Section("Számonkérés") { NavigationLink(value: test) { TestRow(test: test, now: HomeLogic.now(Date())) }.accessibilityIdentifier("lessonTest") }
        }
        if let hw {
            Section("Házi feladat") {
                NavigationLink(value: hw) { LabeledContent("Határidő", value: hw.due.hu("MMMMd EEEE")) }.accessibilityIdentifier("lessonHomework")
                if let state = OwnMarks.shared.homeworkState(hw) { LabeledContent("Állapot", value: state) }
                HTMLText(html: hw.html ?? "")
            }
        }
    }

    @ViewBuilder private func hiding(_ lesson: Lesson) -> some View {
        if !lesson.isEvent {
            Section {
                HideLessonButton(lesson: lesson)
            } header: { GroupGap() } footer: { Note {
                if !HiddenLessons.shared.isHidden(lesson) { Text("Elrejtheted az órát, ha szerepel az órarendben, de nem tartják meg.") }
            } }
        }
    }
}

struct GradeDetail: View {
    let grade: Grade
    @Environment(AppStore.self) private var store

    var body: some View {
        // Neptun's `kindText` is the term and `mode` the course code; it dates no result, only Firka's first download
        let university = store.data.university
        let grade = self.grade.latest(in: store.visibleGrades)
        ThemeList {
            HStack {
                Spacer()
                GradeBadge(text: grade.badge, grade: grade.level, size: 90)
                Spacer()
            }
            .listRowBackground(Color.clear)
            Section {
                if let t = grade.topic { LabeledContent("Téma", value: t) }
                LabeledContent(university ? "Félév" : "Típus", value: grade.kindText ?? "")
                if let m = grade.mode { LabeledContent(university ? "Tárgykód" : "Mód", value: m) }
                if university, let c = grade.credit { LabeledContent("Kredit", value: c.creditText) }
                if let w = grade.weight { LabeledContent("Súly", value: "\(w)%") }
                if let s = grade.valueText { LabeledContent("Érték", value: s) }
                if let t = grade.teacher { LabeledContent("Tanár", value: t.renamedTeacher) }
                if university {
                    LabeledContent("Megjelent a Firkában", value: grade.date.hu("yMMMMd"))
                } else {
                    LabeledContent("Dátum", value: grade.date.hu("yMMMMd"))
                    LabeledContent("Rögzítve", value: grade.recorded.hu("yMMMMd"))
                }
            }
        }
        .fullTitle(grade.subject.name)
    }
}

struct HomeworkDetail: View {
    let hw: Homework
    @Environment(AppStore.self) private var store

    var body: some View {
        let hw = self.hw.latest(in: store.data.homework)
        ThemeList {
            Section {
                LabeledContent("Feladva", value: hw.given.hu("MMMMd EEEE"))
                LabeledContent("Határidő", value: hw.due.hu("MMMMd EEEE"))
                if let state = OwnMarks.shared.homeworkState(hw) { LabeledContent("Állapot", value: state) }
                if let t = hw.teacher { LabeledContent("Tanár", value: t.renamedTeacher) }
            }
            Section("Feladat") { HTMLText(html: hw.html ?? "") }
            if hw.done != true {
                Section {
                    HomeworkTickButton(hw: hw).accessibilityIdentifier("homeworkTick")
                } header: { GroupGap() } footer: { Note { Text("Csak ezen a telefonon jelölöd késznek, a tanárod nem látja.") } }
            }
        }
        .fullTitle(hw.subject.name)
    }
}

struct TestDetail: View {
    let test: AnnouncedTest
    @Environment(AppStore.self) private var store

    var body: some View {
        let test = self.test.latest(in: store.data.tests)
        // its lesson only when certain and current (`HomeLogic.confirmedLesson`); otherwise KRÉTA's number, not a guess
        let lesson = HomeLogic.confirmedLesson(of: test, in: store.knownLessons, verified: store.trustedWeeks(at: HomeLogic.now(Date())))
        ThemeList {
            LabeledContent("Dátum", value: test.date.hu("MMMMd EEEE"))
            if let l = lesson {
                LabeledContent("Óra", value: [l.number.map { "\($0). óra" }, l.testTime].compactMap { $0 }.joined(separator: " · "))
                if let r = l.room?.knownRoom, !l.cancelled { LabeledContent("Terem", value: r) }
            } else if let n = test.lessonNumber {
                LabeledContent("Óra", value: "\(n).")
            } else {
                LabeledContent("Óra", value: "nem ismert")
            }
            if let m = test.mode { LabeledContent("Mód", value: m) }
            if let t = test.topic { LabeledContent("Téma", value: t) }
            if let t = test.teacher { LabeledContent("Tanár", value: t.renamedTeacher) }
            LabeledContent("Bejelentve", value: test.announced.hu("MMMMd"))
        }
        .fullTitle(test.subject.name)
    }
}
