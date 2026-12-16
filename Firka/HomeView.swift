import SwiftUI

struct HomeView: View {
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let now = HomeLogic.now(ctx.date)
                list(now: now)
                    .navigationTitle(HomeLogic.greeting(name: store.data.studentName, hour: Calendar.hu.component(.hour, from: now)))
            }
            .refreshable { await store.refresh() }
            .navigationDestination(for: Lesson.self) { LessonDetail(lesson: $0) }
            .navigationDestination(for: Grade.self) { GradeDetail(grade: $0) }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: MoreView.Page.self) { page in
                switch page {
                case .tests: TestsList()
                default: HomeworkList()
                }
            }
        }
    }

    @ViewBuilder
    private func list(now: Date) -> some View {
        let data = store.data
        let (current, next, day, dayLessons) = HomeLogic.today(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden)
        let tests = HomeLogic.upcomingTests(data.tests, lessons: data.lessons, now: now)
        let rowTests = HomeLogic.rowTests(tests, lessons: data.lessons)
        let homework = HomeLogic.openHomework(data.homework, today: now.startOfDay)
        let recent = GradesLogic.newestFirst(store.visibleGrades).prefix(5)
        let freshness = HomeLogic.freshness(updated: data.updated, syncedWeeks: data.syncedWeeks, error: store.error, now: now)

        List {
            if let err = store.error {
                Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
            }

            // arriving at the lesson comes first: what and where, then the new grades
            Section {
                if let lesson = current ?? next {
                    NavigationLink(value: lesson) {
                        NowCard(title: current != nil ? "Most" : lesson.start.startOfDay == now.startOfDay ? "Következő óra"
                                    : "Következő óra – \(lesson.start.hu("EEEE"))", lesson: lesson, now: now)
                    }
                    .accessibilityIdentifier("nowCard")
                } else if freshness == .fresh {
                    Text("Nincs több óra a következő két hétben 🎉").foregroundStyle(.secondary)
                } else if freshness == .neverLoaded && !store.loading {
                    Text("Nem sikerült betölteni az órarendet.").foregroundStyle(.secondary)
                }
                // the timetable at hand isn't today's: say since when, and offer to try again, by the lessons
                if case .stale(let since) = freshness {
                    Text("Az órarend legutóbbi sikeres frissítése: \(since.hu("MMMd HH:mm"))").font(.footnote).foregroundStyle(.secondary)
                }
                if freshness == .incomplete {
                    Text("Az órarend egy részét még nem sikerült letölteni.").font(.footnote).foregroundStyle(.secondary)
                }
                if freshness != .fresh && !store.loading {
                    Button("Újrapróbálás") { Task { await store.refresh() } }.accessibilityIdentifier("homeRetry")
                }
            }

            NewGradesSection()

            if !dayLessons.isEmpty {
                Section(day == now.startOfDay ? "Mai órák" : day.hu("EEEE, MMMM d.").capitalizedFirst) {
                    ForEach(dayLessons) { l in
                        let over = l.end <= now
                        NavigationLink(value: l) {
                            LessonRow(lesson: l, active: l.id == current?.id, test: over ? nil : rowTests[l], testOver: over)
                        }
                    }
                }
            }

            if !tests.isEmpty {
                let (shown, more) = HomeLogic.preview(tests)
                Section("Közelgő számonkérések") {
                    ForEach(shown) { t in NavigationLink(value: t) { TestRow(test: t) } }
                    if more { NavigationLink("Összes megtekintése", value: MoreView.Page.tests).accessibilityIdentifier("allTests") }
                }
            }

            if !homework.isEmpty {
                let (shown, more) = HomeLogic.preview(homework)
                Section("Házi feladatok") {
                    ForEach(shown) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } }
                    if more { NavigationLink("Összes megtekintése", value: MoreView.Page.homework).accessibilityIdentifier("allHomework") }
                }
            }

            if !recent.isEmpty {
                Section("Legutóbbi jegyek") {
                    ForEach(Array(recent)) { g in NavigationLink(value: g) { GradeRow(grade: g) } }
                    if store.visibleGrades.count > recent.count {
                        Button("Összes jegy") { openURL(AppTab.recentGrades) }.accessibilityIdentifier("allGrades")
                    }
                }
            }

            if let u = data.updated {
                Text("Frissítve: \(u.hu("MMMd HH:mm"))").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .overlay { if store.loading && data.updated == nil { ProgressView("Betöltés…") } }
    }
}

struct NowCard: View {
    let title: String
    let lesson: Lesson
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.bold()).foregroundStyle(.tint)
            // a long name (or large text) wraps and the room beside it is never cut (ViewThatFits can keep a List row from
            // settling); the room sits centred beside the name and the substitute
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text(lesson.title).font(.title2.bold())
                    if let sub = lesson.substitute?.renamedTeacher {
                        Label("Helyettesít: \(sub)", systemImage: "person.2.fill").font(.subheadline).foregroundStyle(Color.substituted)
                    }
                }
                Spacer(minLength: 8)
                room
            }
            if lesson.start <= now {
                let total = lesson.end.timeIntervalSince(lesson.start)
                ProgressView(value: min(now.timeIntervalSince(lesson.start), total), total: total)
                Text("Még \(HomeLogic.minutesLeft(until: lesson.end, now: now)) perc · vége \(lesson.end.time)")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("\(lesson.start.time) – \(lesson.end.time) · \(lesson.start, style: .relative) múlva")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var room: some View {
        if let room = lesson.room { Text(room).font(.headline).foregroundStyle(.secondary).fixedSize() }
    }
}
