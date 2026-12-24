import SwiftUI

struct HomeView: View {
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store
    /// The finished lessons' row opened by hand: kept across the timeline's redraws.
    @State private var finishedOpen = false
    /// The data's state, on demand (Package 4, concept C).
    @State private var statusOpen = false
    /// A revealed grade tapped: its page.
    @State private var openedGrade: Grade?

    /// Home's own pushed pages.
    enum Route: Hashable { case search, grades }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let now = HomeLogic.now(ctx.date)
                list(now: now)
                    .navigationTitle(HomeLogic.greeting(name: store.data.studentName, hour: Calendar.hu.component(.hour, from: now)))
                    .toolbar {
                        // KRÉTA's: its results open the school's pages (a university's come with Neptun, #197)
                        if !store.data.university {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink(value: Route.search) { Image(systemName: "magnifyingglass") }
                                    .accessibilityLabel("Keresés")
                                    .accessibilityIdentifier("homeSearch")
                            }
                        }
                    }
            }
            .refreshable { await store.refresh() }
            // past a break, the next school day (#117): once per sync, whichever of Home and Órarend asks first
            .task(id: store.data.updated) { store.searchAhead(from: HomeLogic.now(Date())) }
            .navigationDestination(for: Lesson.self) { LessonDetail(lesson: $0) }
            .navigationDestination(for: Grade.self) { GradeDetail(grade: $0) }
            .navigationDestination(item: $openedGrade) { GradeDetail(grade: $0) }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .search: SearchView()
                case .grades: AllGradesList()
                }
            }
            .navigationDestination(for: Subject.self) { SubjectView(subject: $0) }  // a search result
            .navigationDestination(for: Absence.self) { AbsenceDetail(absence: $0) }
            .navigationDestination(for: StatsRoute.self) { StatsDestination(route: $0) }
            .sheet(isPresented: $statusOpen) { StatusDetails().presentationDetents([.medium, .large]) }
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
        let freshness = HomeLogic.freshness(updated: data.updated, syncedWeeks: data.syncedWeeks, now: now)
        let hiddenToday = data.lessons.filter { $0.start.startOfDay == day && !$0.isEvent && HiddenLessons.shared.isHidden($0) }
        let card = HomeLogic.card(dayLessons, now: now, next: next, freshness: freshness, hidden: hiddenToday)
        // only told from a timetable that is today's, and once: in the lesson card's place, else in Mai órák (#108)
        let free = freshness == .fresh
            ? HomeLogic.lessonFree(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden, ahead: store.ahead(after: now)) : nil
        // only worked out for a section that shows them (today's rows mark their tests too)
        let tests = sections.contains(.tests) || sections.contains(.today)
            ? HomeLogic.upcomingTests(data.tests, lessons: data.lessons, verified: store.trustedWeeks(at: now), now: now) : []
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
            // concept C: one line when something is wrong (a failed sync says it; else the lists kept from before, else the
            // timetable weeks that didn't come, #195), its details and the retry a tap away; nothing while everything is
            // current. The details are KRÉTA's parts: a university's line is just the line (#197).
            if let line = store.error ?? stale ?? (freshness == .incomplete ? "Az órarend egy részét még nem sikerült letölteni." : nil) {
                let label = Label(line, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier(store.error == nil ? "homeStale" : "homeError")
                if store.loginPostponed {  // AUD-005 the expired login is the reason: the way to renew it
                    Button { store.needsReauth = true } label: { HStack { label; Spacer(minLength: 8); Disclosure() } }
                        .accessibilityHint("Megnyitja a bejelentkezést.")
                        .accessibilityIdentifier("homeLogin")
                } else if data.university {
                    label
                } else {
                    Button { statusOpen = true } label: {
                        HStack {
                            label
                            Spacer(minLength: 8)
                            Disclosure()
                        }
                    }
                    .accessibilityHint("Megmutatja, mely adatok frissek.")
                    .accessibilityIdentifier("homeStatus")
                }
            }
            // the timetable's state and the retry are never hidden along with the lesson card
            if !sections.contains(.now) { Section { FreshnessNotes(freshness: freshness) } }

            ForEach(sections) { section in
                switch section {
                case .now: nowSection(card: card, now: now, freshness: freshness, free: free)
                case .surprise: NewGradesSection(open: data.university ? nil : { openedGrade = $0 })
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

    /// A section's title; one shown from an earlier download says so, quietly (the line on top has the details).
    private func header(_ title: String, cached: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            if cached {
                Spacer(minLength: 8)
                Text("korábbi adat").font(.caption).foregroundStyle(Color.pending).textCase(nil).accessibilityIdentifier("cachedTag")
            }
        }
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
            Section {
                ForEach(shown) { t in NavigationLink(value: t) { TestRow(test: t) } }
                if more { NavigationLink("Összes számonkérés", value: MoreView.Page.tests).accessibilityIdentifier("allTests") }
            } header: { header("Közelgő számonkérések", cached: store.data.failed.contains("tests")) }
        }
    }

    @ViewBuilder
    private func homeworkSection(now: Date, limit: Int) -> some View {
        let homework = HomeLogic.openHomework(store.data.homework, today: now.startOfDay)
        if !homework.isEmpty {
            let (shown, more) = HomeLogic.preview(homework, limit: limit)
            Section {
                ForEach(shown) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } }
                if more { NavigationLink("Összes házi feladat", value: MoreView.Page.homework).accessibilityIdentifier("allHomework") }
            } header: { header("Házi feladatok", cached: store.data.failed.contains("homework")) }
        }
    }

    @ViewBuilder
    private func gradesSection(limit: Int) -> some View {
        let recent = GradesLogic.newestFirst(store.visibleGrades).prefix(limit)
        if !recent.isEmpty {
            Section {
                ForEach(Array(recent)) { g in NavigationLink(value: g) { GradeRow(grade: g) } }
                if store.visibleGrades.count > recent.count {
                    NavigationLink("Összes jegy", value: Route.grades).accessibilityIdentifier("allGrades")
                }
            } header: { header("Legutóbbi jegyek", cached: store.data.failed.contains("grades")) }
        }
    }

    @ViewBuilder
    private func messagesSection(limit: Int) -> some View {
        let messages = store.data.messages.sorted { $0.date > $1.date }
        if !messages.isEmpty {
            let (shown, more) = HomeLogic.preview(messages, limit: limit)
            Section {
                ForEach(shown) { m in
                    NavigationLink(value: m) { MessagePreviewRow(message: m, starred: store.data.starredMessageIDs?.contains(m.id) == true) }
                        .accessibilityIdentifier("homeMessage")
                }
                if more { NavigationLink("Összes üzenet", value: MoreView.Page.messages).accessibilityIdentifier("allMessages") }
            } header: { header("Legutóbbi üzenetek", cached: store.data.failed.contains { $0.hasPrefix("messages.") }) }
        }
    }

    @ViewBuilder
    private func absencesSection() -> some View {
        if !store.data.absences.isEmpty {
            let stats = AbsenceStats(store.data.absences)
            Section {
                Button { openURL(URL(string: "firka://absences")!) } label: {
                    LabeledContent {
                        Disclosure()
                    } label: {
                        Text(AbsenceStats.summary(stats)).foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("homeAbsences")
            } header: { header("Hiányzások", cached: store.data.failed.contains("absences")) }
        }
    }
}

/// The chevron a List draws after a NavigationLink, for a row that opens something else.
struct Disclosure: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }
}

/// #232 A message on Home: what about, from whom, when; never its text. Two messages with one title are told apart by their
/// sender (each has its own id, none is left out).
private struct MessagePreviewRow: View {
    let message: Message
    let starred: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let m = message, large = typeSize.isAccessibilitySize
        (large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if m.unread {
                        Circle().fill(Color.accent).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                            .accessibilityLabel("Olvasatlan")
                    }
                    Text(m.title).fontWeight(m.unread ? .semibold : .regular).lineLimit(large ? nil : 2)
                }
                if let sender = m.author?.meaningful { Text(sender).font(.subheadline).foregroundStyle(.secondary).lineLimit(large ? nil : 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                if starred { Image(systemName: "star.fill").foregroundStyle(Color.accent).accessibilityLabel("Csillagozva") }
                if !m.attachments.isEmpty { Image(systemName: "paperclip").foregroundStyle(.secondary).accessibilityLabel("Csatolmány") }
                Text(m.date.hu(Calendar.hu.isDate(m.date, equalTo: HomeLogic.now(Date()), toGranularity: .year) ? "MMMd" : "yMMMd")).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The timetable's state on Home: since when it's out of date, and a retry (that part of it didn't load: the line on top).
private struct FreshnessNotes: View {
    @Environment(AppStore.self) private var store
    let freshness: HomeLogic.Freshness

    var body: some View {
        if case .stale(let since) = freshness {
            Text("Az órarend legutóbbi sikeres frissítése: \(since.hu("MMMd HH:mm"))").font(.footnote).foregroundStyle(.secondary)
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
                Disclosure()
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
                if let room = lesson.room?.knownRoom { Text(room).font(.headline).foregroundStyle(.secondary).fixedSize() }
            }
            if card.kind == .lesson || card.kind == .last {
                let total = lesson.end.timeIntervalSince(lesson.start)
                ProgressView(value: min(now.timeIntervalSince(lesson.start), total), total: total)
            }
            Text(timeLine).font(.subheadline).foregroundStyle(.secondary)
            if let then = card.then {
                Divider()
                ThenLine(then: then)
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

/// The card's last line: the lesson after this one, when and where.
struct ThenLine: View {
    let then: Lesson

    var body: some View {
        let next = Text("UTÁNA").font(.caption.bold()).foregroundStyle(.secondary)
        let name = Text(then.title).font(.body.weight(.semibold))
        let place = Text([then.start.time, then.room?.knownRoom].compactMap { $0 }.joined(separator: " · "))
            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        // under each other where one line is too short: beside the time the name broke into letters (AUD-003)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { next; name; Spacer(minLength: 8); place }.lineLimit(1)
            VStack(alignment: .leading, spacing: 2) { next; name; place }
        }
    }
}

/// What is current and what is from before (concept C): each part, the last good sync, and the retry.
struct StatusDetails: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let d = store.data, now = HomeLogic.now(Date())
        let fresh = HomeLogic.freshness(updated: d.updated, syncedWeeks: d.syncedWeeks, now: now)
        NavigationStack {
            List {
                Section {
                    ForEach(HomeLogic.sources(d, syncFailed: store.syncFailed, freshness: fresh, now: now), id: \.name) { s in
                        LabeledContent(s.name) {
                            switch s.state {
                            case .fresh: Text("friss")
                            case .partial: Text("részben friss").foregroundStyle(Color.pending)
                            case .cached: Text("korábbi adat").foregroundStyle(Color.pending)
                            case .missing: Text("nem töltődött le").foregroundStyle(Color.pending)
                            }
                        }
                    }
                } footer: {
                    if let u = d.updated { Text("Utolsó sikeres frissítés: \(u.hu("MMMd HH:mm")). A korábbi adat a legutóbb letöltött változat.") }
                }
                Section {
                    Button("Újrapróbálás") { Task { await store.refresh() }; dismiss() }
                        .accentAction().disabled(store.loading).accessibilityIdentifier("statusRetry")
                }
            }
            .navigationTitle("Adatok állapota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Kész") { dismiss() } } }
        }
    }
}
