import SwiftUI

struct HomeView: View {
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store
    /// The finished lessons' row opened by hand: kept across the timeline's redraws.
    @State private var finishedOpen = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let now = HomeLogic.now(ctx.date)
                list(now: now)
                    .navigationTitle(HomeLogic.greeting(name: store.data.studentName, hour: Calendar.hu.component(.hour, from: now)))
            }
            .refreshable { await store.refresh() }
            // past a break, the next school day (#117): once per sync, whichever of Home and Órarend asks first
            .task(id: store.data.updated) { store.searchAhead(from: HomeLogic.now(Date())) }
            .navigationDestination(for: Lesson.self) { LessonDetail(lesson: $0) }
            .navigationDestination(for: Grade.self) { GradeDetail(grade: $0) }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
            .navigationDestination(for: MoreView.Page.self) { page in
                switch page {
                case .tests: TestsList()
                case .messages: MessagesList()
                default: HomeworkList()
                }
            }
        }
    }

    @ViewBuilder
    private func list(now: Date) -> some View {
        let data = store.data
        let p = Personalization.shared
        let sections = p.home.visible(university: data.university)
        let (current, next, day, dayLessons) = HomeLogic.today(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden)
        let freshness = HomeLogic.freshness(updated: data.updated, syncedWeeks: data.syncedWeeks, error: store.error, now: now)
        let card = HomeLogic.card(dayLessons, now: now, next: next, freshness: freshness)
        // only told from a timetable that is today's, and once: in the lesson card's place, else in Mai órák (#108)
        let free = freshness == .fresh
            ? HomeLogic.lessonFree(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden, ahead: store.ahead(after: now)) : nil
        // only worked out for a section that shows them (today's rows mark their tests too)
        let tests = sections.contains(.tests) || sections.contains(.today)
            ? HomeLogic.upcomingTests(data.tests, lessons: data.lessons, now: now) : []
        // #157a a test marked in a lesson still to come today is the tests' data too
        let rowTests = HomeLogic.rowTests(tests, lessons: data.lessons)
        let stale = HomeLogic.staleNote(sections, failed: data.failed, testsInToday: dayLessons.contains { $0.end > now && rowTests[$0] != nil })
        // #172 every section shown has nothing to show (and no problem to tell): one line, not a blank Home
        let has = { (s: HomeSection) -> Bool in
            switch s {
            case .now: card != nil || free != nil || freshness != .fresh
            case .surprise: !store.newGradeRows.isEmpty
            case .today: !dayLessons.isEmpty || free != nil
            case .tests: !tests.isEmpty
            case .homework: !HomeLogic.openHomework(data.homework, today: now.startOfDay).isEmpty
            case .grades: !store.visibleGrades.isEmpty
            case .messages: !data.messages.isEmpty
            case .absences: !data.absences.isEmpty
            }
        }
        let nothing = !sections.isEmpty && data.updated != nil && stale == nil && store.error == nil && !sections.contains(where: has)

        List {
            if let err = store.error {
                Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
            }
            if let stale {
                HStack {
                    Label(stale, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
                        .accessibilityIdentifier("homeStale")
                    Spacer(minLength: 8)
                    Button("Újrapróbálás") { Task { await store.refresh() } }
                        .font(.footnote).buttonStyle(.borderless).accentAction().disabled(store.loading)
                }
            }
            // the timetable's state and the retry are never hidden along with the lesson card
            if !sections.contains(.now) { Section { FreshnessNotes(freshness: freshness) } }

            ForEach(sections) { section in
                switch section {
                case .now: nowSection(card: card, now: now, freshness: freshness, free: free)
                case .surprise: NewGradesSection()
                case .today: todaySection(day: day, lessons: dayLessons, current: current, rowTests: rowTests, now: now, fresh: freshness == .fresh,
                                          free: sections.contains(.now) ? nil : free)
                case .tests: testsSection(tests, limit: p.home.limit(.tests))
                case .homework: homeworkSection(now: now, limit: p.home.limit(.homework))
                case .grades: gradesSection(limit: p.home.limit(.grades))
                case .messages: messagesSection(limit: p.home.limit(.messages))
                case .absences: absencesSection()
                }
            }

            if sections.isEmpty {
                Section {
                    Button { openURL(AppTab.personalization) } label: {
                        Label("Minden szakasz el van rejtve. Kezdőlap testreszabása", systemImage: "slider.horizontal.3")
                    }
                    .accentAction()
                    .accessibilityIdentifier("customizeHome")
                }
            } else if nothing {
                Section {
                    Text("A kiválasztott szakaszokban most nincs mit mutatni.").foregroundStyle(.secondary)
                        .accessibilityIdentifier("homeNothing")
                    Button { openURL(AppTab.personalization) } label: {
                        Label("Kezdőlap testreszabása", systemImage: "slider.horizontal.3")
                    }
                    .accentAction()
                    .accessibilityIdentifier("customizeHome")
                }
            }

            if let u = data.updated {
                Text("Frissítve: \(u.hu("MMMd HH:mm"))").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .overlay { if store.loading && data.updated == nil { ProgressView("Betöltés…") } }
    }

    /// Arriving at the lesson comes first: what and where.
    @ViewBuilder
    private func nowSection(card: HomeLogic.Card?, now: Date, freshness: HomeLogic.Freshness, free: TimetableNav.Ahead?) -> some View {
        Section {
            if let card {
                NavigationLink(value: card.lesson) { NowCard(card: card, now: now) }
                .accessibilityIdentifier("nowCard")
            } else if let free {
                FreeRow(free: free)
            } else if freshness == .neverLoaded && !store.loading {
                Text("Nem sikerült betölteni az órarendet.").foregroundStyle(.secondary)
            }
            FreshnessNotes(freshness: freshness)
        }
    }

    @ViewBuilder
    private func todaySection(day: Date, lessons: [Lesson], current: Lesson?, rowTests: [Lesson: AnnouncedTest], now: Date, fresh: Bool,
                              free: TimetableNav.Ahead?) -> some View {
        if lessons.isEmpty, let free {
            Section("Mai órák") { FreeRow(free: free) }
        } else if !lessons.isEmpty {
            // the finished ones in one row (Személyre szabás); never the one going on
            let finished = Personalization.shared.collapseFinished ? HomeLogic.finished(lessons, now: now) : []
            let shown = finishedOpen ? lessons : lessons.filter { !finished.contains($0) }
            // how many are left and until when, and the day's changes: only from a timetable that is today's
            let summary = fresh ? HomeLogic.daySummary(lessons, now: now) : nil
            Section {
                if fresh {
                    ForEach(HomeLogic.dayChanges(lessons), id: \.text) { c in
                        Label(c.text, systemImage: c.cancelled ? "xmark.circle" : "person.2.fill")
                            .font(.subheadline).foregroundStyle(c.cancelled ? Color.cancelled : Color.substituted)
                            .accessibilityIdentifier("dayChange")
                    }
                }
                if !finished.isEmpty {
                    Button { withAnimation(.snappy(duration: 0.2)) { finishedOpen.toggle() } } label: {
                        Label { Text("\(finished.count) befejezett óra").foregroundStyle(.primary) } icon: {
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .rotationEffect(.degrees(finishedOpen ? 90 : 0))
                        }
                    }
                    .accessibilityLabel("\(finished.count) befejezett óra")
                    .accessibilityValue(finishedOpen ? "kinyitva" : "összecsukva")
                    .accessibilityHint(finishedOpen ? "Összecsukja őket." : "Megmutatja őket.")
                    .accessibilityIdentifier("finishedLessons")
                }
                ForEach(shown) { l in
                    let over = l.end <= now
                    NavigationLink(value: l) {
                        LessonRow(lesson: l, active: l.id == current?.id, test: over ? nil : rowTests[l], testOver: over)
                    }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text(day == now.startOfDay ? "Mai órák" : day.hu("EEEE, MMMM d.").capitalizedFirst)
                    Spacer(minLength: 8)
                    if let summary {
                        Text("\(summary.whole ? "" : "még ")\(summary.count) óra · \(summary.end.time)-ig")
                            .font(.subheadline.weight(.semibold))  // the header's own colour and weight: its contrast
                            .accessibilityIdentifier("daySummary")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func testsSection(_ tests: [AnnouncedTest], limit: Int) -> some View {
        if !tests.isEmpty {
            let (shown, more) = HomeLogic.preview(tests, limit: limit)
            Section("Közelgő számonkérések") {
                ForEach(shown) { t in NavigationLink(value: t) { TestRow(test: t) } }
                if more { NavigationLink("Összes megtekintése", value: MoreView.Page.tests).accessibilityIdentifier("allTests") }
            }
        }
    }

    @ViewBuilder
    private func homeworkSection(now: Date, limit: Int) -> some View {
        let homework = HomeLogic.openHomework(store.data.homework, today: now.startOfDay)
        if !homework.isEmpty {
            let (shown, more) = HomeLogic.preview(homework, limit: limit)
            Section("Házi feladatok") {
                ForEach(shown) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } }
                if more { NavigationLink("Összes megtekintése", value: MoreView.Page.homework).accessibilityIdentifier("allHomework") }
            }
        }
    }

    @ViewBuilder
    private func gradesSection(limit: Int) -> some View {
        let recent = GradesLogic.newestFirst(store.visibleGrades).prefix(limit)
        if !recent.isEmpty {
            Section("Legutóbbi jegyek") {
                ForEach(Array(recent)) { g in NavigationLink(value: g) { GradeRow(grade: g) } }
                if store.visibleGrades.count > recent.count {
                    Button("Összes jegy") { openURL(AppTab.recentGrades) }.accentAction().accessibilityIdentifier("allGrades")
                }
            }
        }
    }

    @ViewBuilder
    private func messagesSection(limit: Int) -> some View {
        let messages = store.data.messages.sorted { $0.date > $1.date }
        if !messages.isEmpty {
            let (shown, more) = HomeLogic.preview(messages, limit: limit)
            Section("Legutóbbi üzenetek") {
                ForEach(shown) { m in NavigationLink(value: m) { MessageRow(message: m, sender: nil, starred: store.data.starredMessageIDs?.contains(m.id) == true) } }
                if more { NavigationLink("Összes megtekintése", value: MoreView.Page.messages).accessibilityIdentifier("allMessages") }
            }
        }
    }

    @ViewBuilder
    private func absencesSection() -> some View {
        if !store.data.absences.isEmpty {
            let stats = AbsenceStats(store.data.absences)
            Section("Hiányzások") {
                Button { openURL(URL(string: "firka://absences")!) } label: {
                    LabeledContent {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    } label: {
                        Text(AbsenceStats.summary(stats)).foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("homeAbsences")
            }
        }
    }
}

/// The timetable's state on Home: since when it's out of date, or that part of it didn't load, and a retry.
private struct FreshnessNotes: View {
    @Environment(AppStore.self) private var store
    let freshness: HomeLogic.Freshness

    var body: some View {
        if case .stale(let since) = freshness {
            Text("Az órarend legutóbbi sikeres frissítése: \(since.hu("MMMd HH:mm"))").font(.footnote).foregroundStyle(.secondary)
        }
        if freshness == .incomplete {
            Text("Az órarend egy részét még nem sikerült letölteni.").font(.footnote).foregroundStyle(.secondary)
        }
        if freshness != .fresh && !store.loading {
            Button("Újrapróbálás") { Task { await store.refresh() } }.accentAction().accessibilityIdentifier("homeRetry")
        }
    }
}

/// No lesson ahead (#108, #117): the next school day when a downloaded week has it, otherwise how far the timetable is
/// known (never as the end of the break), or that the rest are hidden. A tap opens Órarend.
private struct FreeRow: View {
    let free: TimetableNav.Ahead
    @Environment(\.openURL) private var openURL

    var body: some View {
        let (title, detail) = switch free {
        case .lesson(let start): ("Következő tanítási nap", TimetableNav.dayText(start).capitalizedFirst)
        case .searching: ("Következő tanítási nap", "Keresés…")
        case .unknown(let end): ("Nincs több ismert órád", "Az órarended \(TimetableNav.untilText(end)) érhető el.")
        case .failed(let end): ("Nincs több ismert órád", "Az órarended \(TimetableNav.untilText(end)) érhető el, a további heteket nem sikerült letölteni.")
        case .onlyHidden: ("Nincs több látható órád", "A hátralévő óráidat elrejtetted.")
        }
        Button { openURL(URL(string: "firka://timetable")!) } label: {
            LabeledContent {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(.primary)
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("homeFree")
    }
}

/// Package 2 D3: what is on now, and where next (`HomeLogic.card`); how many are left and until when is the day section's.
struct NowCard: View {
    let card: HomeLogic.Card
    let now: Date

    var body: some View {
        let lesson = card.lesson
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.bold()).foregroundStyle(Color.accent)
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
                if let room = lesson.room { Text(room).font(.headline).foregroundStyle(.secondary).fixedSize() }
            }
            if card.kind == .lesson || card.kind == .last {
                let total = lesson.end.timeIntervalSince(lesson.start)
                ProgressView(value: min(now.timeIntervalSince(lesson.start), total), total: total)
            }
            Text(timeLine).font(.subheadline).foregroundStyle(.secondary)
            if let then = card.then {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("UTÁNA").font(.caption.bold()).foregroundStyle(.secondary)
                    Text(then.title).font(.body.weight(.semibold))
                    Spacer(minLength: 8)
                    Text([then.start.time, then.room].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("nowCardThen")
            }
        }
        .padding(.vertical, 4)
    }

    private var title: String {
        let lesson = card.lesson
        switch card.kind {
        case .before: return "Következő óra"
        case .lesson: return "Most"
        case .last: return "Most · utolsó óra"
        case .gap: return "Szünet · még \(HomeLogic.duration(until: lesson.start, now: now))"
        case .free: return "Lyukasóra · még \(HomeLogic.duration(until: lesson.start, now: now))"
        case .nextDay: return "Következő óra – \(lesson.start.hu("EEEE"))"
        }
    }

    private var timeLine: String {
        let lesson = card.lesson, span = "\(lesson.start.time)–\(lesson.end.time)"
        switch card.kind {
        case .lesson, .last: return "Még \(HomeLogic.minutesLeft(until: lesson.end, now: now)) perc · \(lesson.end.time)-kor vége"
        case .before: return "\(span) · \(HomeLogic.duration(until: lesson.start, now: now)) múlva"
        case .gap, .free: return span
        case .nextDay:
            let tomorrow = lesson.start.startOfDay == now.startOfDay.adding(days: 1)
            return "\(tomorrow ? "Holnap" : lesson.start.hu("MMMd").capitalizedFirst) · \(span)"
        }
    }
}
