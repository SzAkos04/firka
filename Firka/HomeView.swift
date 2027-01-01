import SwiftUI

struct HomeView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme
    @Environment(AppStore.self) private var store
    /// The finished lessons' row opened by hand: kept across the timeline's redraws.
    @State private var finishedOpen = false
    /// The data's state, on demand.
    @State private var recap: YearRecap?
    @State private var statusOpen = false
    @State private var width = CGFloat.infinity
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var path = NavigationPath()

    /// Home's own pushed pages.
    enum Route: Hashable {
        case search, grades
        @MainActor @ViewBuilder var screen: some View {
            switch self {
            case .search: SearchView()
            case .grades: AllGradesList()
            }
        }
    }
    /// All of it, or a half (iPhone Duo's inner display).
    private enum Part { case whole, left, right }

    var body: some View {
        HalvesView(path: $path, returns: true) { two in page(two ? .left : .whole) } other: { page(.right) }
            .recapCover($recap)
            .sheet(isPresented: $statusOpen) { StatusDetails().presentationDetents([.medium, .large]) }
            // past a break, the next school day: once per sync, whichever of Home and Órarend asks first
            .task(id: store.data.updated) { store.searchAhead(from: HomeLogic.now(Date())) }
    }

    private func page(_ part: Part) -> some View {
        TimelineView(.periodic(from: .now, by: HomeLogic.redraw)) { ctx in
            let now = HomeLogic.now(ctx.date)
            list(now: now, part)
                .toolbarTitleDisplayMode(part == .right ? .inline : part == .left ? .inlineLarge : .automatic)
                .navigationTitle(part == .right ? "" : HomeLogic.greeting(name: store.data.studentName, hour: Calendar.hu.component(.hour, from: now),
                                                     fits: { theme.style.largeTitleFits($0, typeSize, in: width) }))
                .toolbar {
                    // a bar without anything in it goes, and the sections begin above the left half's
                    if part == .right { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
                    // KRÉTA's: its results open the school's pages (a university's come with Neptun)
                    if !store.data.university, part != .left {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink(value: Route.search) { Image(systemName: "magnifyingglass") }
                                .accessibilityLabel("Keresés")
                                .accessibilityIdentifier("homeSearch")
                        }
                    }
                }
        }
        .refreshable { await store.pulled() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if part != .right { width = $0 } }
    }

    @ViewBuilder
    private func list(now: Date, _ part: Part) -> some View {
        let data = store.shown, now = store.firstSync ? Skeleton.now : now
        let p = Personalization.shared
        let all = p.home.visible(university: data.university), halves = HomeLogic.halves(all)
        let sections = switch part { case .whole: all; case .left: halves.left; case .right: halves.right }
        let (current, next, day, dayLessons) = HomeLogic.today(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden)
        let freshness = HomeLogic.freshness(updated: data.updated, syncedWeeks: data.syncedWeeks, now: now)
        let hiddenToday = data.lessons.filter { $0.start.startOfDay == day && !$0.isEvent && HiddenLessons.shared.isHidden($0) }
        let card = HomeLogic.card(dayLessons, now: now, next: next, freshness: freshness, hidden: hiddenToday)
        // only told from a timetable that is today's, and once: in the lesson card's place, else in Mai órák
        let free = freshness == .fresh
            ? HomeLogic.lessonFree(data.lessons, now: now, isHidden: HiddenLessons.shared.isHidden, ahead: store.ahead(after: now)) : nil
        // only worked out for a section that shows them (today's rows mark their tests too)
        let tests = sections.contains(.tests) || sections.contains(.today)
            ? HomeLogic.upcomingTests(data.tests, lessons: data.lessons, verified: store.trustedWeeks(at: now), now: now) : []
        // a test marked in a lesson still to come today is the tests' data too
        let rowTests = HomeLogic.rowTests(tests, lessons: data.lessons)
        let stale = HomeLogic.staleNote(all, failed: data.failed, testsInToday: dayLessons.contains { $0.end > now && rowTests[$0] != nil })
        // every section shown has nothing to show (and no problem to tell): one line, not a blank Home
        let has = { (s: HomeSection) -> Bool in
            switch s {
            case .now: card != nil || free != nil || freshness != .fresh
            case .surprise: !store.newGradeRows.isEmpty
            case .today: !dayLessons.isEmpty || free != nil
            case .tests: !tests.isEmpty
            case .homework: !HomeLogic.openHomework(data.homework, today: now.startOfDay, isDone: OwnMarks.shared.isDone).isEmpty
            case .grades: !store.shownGrades.isEmpty
            case .messages: !data.messageList.isEmpty
            case .absences: !data.absences.isEmpty
            }
        }
        let nothing = !sections.isEmpty && data.updated != nil && stale == nil && store.error == nil && !sections.contains(where: has)

        let warning = store.error ?? stale ?? (freshness == .incomplete ? "Az órarend egy részét még nem sikerült letölteni." : nil)
        // the warning's details have the retry (a university's line has none): no second one standing alone further down
        // (the one under the lesson card, or under the timetable's note, stays)
        let retry = warning == nil || (data.university && !store.loginPostponed)
        ThemeList {
            // one line when something is wrong (a failed sync says it; else the lists kept from before, else the
            // timetable weeks that didn't come), its details and the retry a tap away; nothing while everything is
            // current. The details are KRÉTA's parts: a university's line is just the line.
            if part != .right, let line = warning {
                let label = Label(line, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier(store.error == nil ? "homeStale" : "homeError")
                if store.loginPostponed {  // the expired login is the reason: the way to renew it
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
            // the finished year's recap, on top until the next one starts; it is in Jegyek › Bizonyítvány too
            if part != .right { RecapCard(onHome: true, now: now, recap: $recap) }
            // the timetable's state and the retry are never hidden along with the lesson card
            if part != .right, !all.contains(.now) { Section { FreshnessNotes(freshness: freshness, retry: retry) } }

            ForEach(sections) { section in
                switch section {
                case .now: nowSection(card: card, now: now, freshness: freshness, free: free, retry: retry)
                case .surprise: NewGradesSection(open: data.university ? nil : { path.append($0) })
                case .today: todaySection(day: day, lessons: dayLessons, current: current, rowTests: rowTests, now: now, fresh: freshness == .fresh,
                                          free: all.contains(.now) ? nil : free)
                case .tests: testsSection(tests, now: now, limit: p.home.limit(.tests))
                case .homework: homeworkSection(now: now, limit: p.home.limit(.homework))
                case .grades: gradesSection(limit: p.home.limit(.grades))
                case .messages: messagesSection(limit: p.home.limit(.messages))
                case .absences: absencesSection()
                }
            }

            if sections.isEmpty {
                Section {
                    customizeButton(all.isEmpty ? "Minden szakasz el van rejtve. Kezdőlap testreszabása" : "Kezdőlap testreszabása")
                }
            } else if nothing {
                Section {
                    Text("A kiválasztott szakaszokban most nincs mit mutatni.").foregroundStyle(.second)
                        .accessibilityIdentifier("homeNothing")
                    customizeButton("Kezdőlap testreszabása")
                }
            }

            if part != .right, let u = data.updated {
                Text("Frissítve: \(u.hu("MMMd HH:mm"))").font(.caption).foregroundStyle(.second)
                    .frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .skeleton(store.firstSync)
    }

    private func customizeButton(_ title: String) -> some View {
        Button { openURL(AppTab.personalization) } label: { Label(title, systemImage: "slider.horizontal.3") }
            .accentAction()
            .accessibilityIdentifier("customizeHome")
    }

    /// A section's title; one shown from an earlier download says so, quietly (the line on top has the details).
    private func header(_ title: String, cached: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(title)
            if cached {
                Spacer(minLength: 8)
                Text("korábbi adat").font(.caption).foregroundStyle(Color.pending).textCase(nil).accessibilityIdentifier("cachedTag")
            }
        }
        .headerRow()
    }

    /// Arriving at the lesson comes first: what and where.
    @ViewBuilder
    private func nowSection(card: HomeLogic.Card?, now: Date, freshness: HomeLogic.Freshness, free: TimetableNav.Ahead?, retry: Bool) -> some View {
        let apart = theme != .kockas && card != nil  // the card ends round: rows of its section would cut it off square, and hang on it
        Section {
            if let card {
                NavigationLink(value: card.lesson) { NowCard(card: card, now: now).environment(\.nextLesson, card.then.map { next in NextLesson(lesson: next) { path.append(next) } }) }
                    .navigationLinkIndicatorVisibility(.hidden)  // iOS's grey one would be lost on the card's colour
                    .plainRowLink(full: true)
                    .listRowBackground(NowGroundSlot())
                    .accessibilityIdentifier("nowCard")
            } else if let free {
                FreeRow(free: free)
            } else if freshness == .neverLoaded && !store.loading {
                Text("Nem sikerült betölteni az órarendet.").foregroundStyle(.second)
            }
            if !apart { FreshnessNotes(freshness: freshness, retry: retry || card != nil) }
        }
        if apart, freshness != .fresh { Section { FreshnessNotes(freshness: freshness, retry: retry || card != nil) } }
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
                            .labelStyle(Kockas.Mark(ground: c.cancelled ? Kockas.cancelledWash : Kockas.changedWash)).labelStyle(Negyvenot.Mark())
                            .accessibilityIdentifier("dayChange")
                    }
                }
                if !finished.isEmpty {
                    Button { withAnimation(.snappy(duration: 0.2)) { finishedOpen.toggle() } } label: {
                        Label { Text("\(finished.count) befejezett óra").foregroundStyle(.primary) } icon: {
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.second)
                                .rotationEffect(.degrees(finishedOpen ? 90 : 0))
                        }
                    }
                    .labelStyle(Kockas.Mark(ground: .clear)).labelStyle(Negyvenot.Mark())
                    .accessibilityLabel("\(finished.count) befejezett óra")
                    .accessibilityValue(finishedOpen ? "kinyitva" : "összecsukva")
                    .accessibilityHint(finishedOpen ? "Összecsukja őket." : "Megmutatja őket.")
                    .accessibilityIdentifier("finishedLessons")
                }
                ForEach(shown) { l in
                    let over = l.end <= now
                    NavigationLink(value: l) {
                        LessonRow(lesson: l, active: l.id == current?.id, test: over ? nil : rowTests[l], over: over)
                    }
                    .plainRowLink(full: true)
                    .opens(l.occurrence)
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle(day == now.startOfDay ? "Mai órák" : day.hu("EEEE, MMMM d.").capitalizedFirst)
                    Spacer(minLength: 8)
                    if let summary {
                        let left = "\(summary.whole ? "" : "még ")\(summary.count) óra · ", until = "\(summary.end.time)-ig"
                        Text(left + until.unbroken)  // no line break at the hyphen
                            .accessibilityLabel(left + until)
                            .headerSide().foregroundStyle(.second)
                            .accessibilityIdentifier("daySummary")
                    }
                }
                .headerRow()
            }
        }
    }

    @ViewBuilder
    private func testsSection(_ tests: [AnnouncedTest], now: Date, limit: Int) -> some View {
        if !tests.isEmpty {
            let (shown, more) = HomeLogic.preview(tests, limit: limit)
            Section {
                ForEach(shown) { t in NavigationLink(value: t) { TestRow(test: t, now: now) } }
                if more { NavigationLink("Összes számonkérés", value: MoreView.Page.tests).accessibilityIdentifier("allTests") }
            } header: { header("Közelgő számonkérések", cached: store.data.failed.contains("tests")) }
        }
    }

    @ViewBuilder
    private func homeworkSection(now: Date, limit: Int) -> some View {
        let homework = HomeLogic.openHomework(store.shown.homework, today: now.startOfDay, isDone: OwnMarks.shared.isDone)
        if !homework.isEmpty {
            let (shown, more) = HomeLogic.preview(homework, limit: limit)
            Section {
                ForEach(shown) { h in NavigationLink(value: h) { HomeworkRow(hw: h, now: now) } }
                if more { NavigationLink("Összes házi feladat", value: MoreView.Page.homework).accessibilityIdentifier("allHomework") }
            } header: { header("Házi feladatok", cached: store.data.failed.contains("homework")) }
        }
    }

    @ViewBuilder
    private func gradesSection(limit: Int) -> some View {
        let (shown, more) = HomeLogic.preview(GradesLogic.newestFirst(store.shownGrades), limit: limit)
        if !shown.isEmpty {
            Section {
                ForEach(shown) { g in NavigationLink(value: g) { GradeRow(grade: g) }.plainRowLink() }
                if more { NavigationLink("Összes jegy", value: Route.grades).accessibilityIdentifier("allGrades") }
            } header: { header("Legutóbbi jegyek", cached: store.data.failed.contains("grades")) }
        }
    }

    @ViewBuilder
    private func messagesSection(limit: Int) -> some View {
        let messages = store.shown.messages.sorted { $0.date > $1.date }
        if !messages.isEmpty {
            let (shown, more) = HomeLogic.preview(messages, limit: limit)
            Section {
                ForEach(shown) { m in
                    NavigationLink(value: m) {
                        MessageRow(message: m, sender: store.shown.messageList.first { $0.id == m.id }?.author?.renamedTeacher,
                                   starred: store.data.starredMessageIDs?.contains(m.id) == true, excerpt: false)
                    }
                    .accessibilityIdentifier("homeMessage")
                }
                if more { NavigationLink("Összes üzenet", value: MoreView.Page.messages).accessibilityIdentifier("allMessages") }
            } header: { header("Legutóbbi üzenetek", cached: store.data.failed.contains { $0.hasPrefix("messages.") }) }
        }
    }

    @ViewBuilder
    private func absencesSection() -> some View {
        if !store.shown.absences.isEmpty {
            Section {
                Button { openURL(AppTab.absences.url) } label: {
                    // not LabeledContent: a wrapped summary pushed the arrow under itself
                    HStack {
                        Text(AbsenceStats(store.shown.absences).summary).foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Disclosure()
                    }
                }
                .accessibilityIdentifier("homeAbsences")
            } header: { header("Hiányzások", cached: store.data.failed.contains("absences")) }
        }
    }
}

/// The timetable's state on Home: since when it's out of date, and a retry (that part of it didn't load: the line on top).
private struct FreshnessNotes: View {
    @Environment(AppStore.self) private var store
    let freshness: HomeLogic.Freshness
    /// False while the line on top offers it and nothing here goes with the button.
    let retry: Bool

    var body: some View {
        let since: Date? = if case .stale(let date) = freshness { date } else { nil }
        if let since {
            Text("Az órarend legutóbbi sikeres frissítése: \(since.hu("MMMd HH:mm"))").font(.footnote).foregroundStyle(.second)
        }
        if (retry || since != nil) && freshness != .fresh && !store.loading {
            Button("Újrapróbálás") { Task { await store.refresh() } }.accentAction().accessibilityIdentifier("homeRetry")
        }
    }
}

/// No lesson ahead: the next school day when a downloaded week has it, otherwise how far the timetable is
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
        Button { openURL(Shared.timetableLink) } label: {
            LabeledContent {
                Disclosure()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(.primary)
                        Text(detail).font(.caption).foregroundStyle(.second)
                    }
                } icon: {
                    Image(systemName: "sun.max").foregroundStyle(.second)
                }
            }
        }
        .accessibilityIdentifier("homeFree")
    }
}

/// What is on now, and where next (`HomeLogic.card`); how many are left and until when is the day section's.
struct NowCard: View {
    let card: HomeLogic.Card
    let now: Date

    var body: some View { NowCardSlot(content: NowContent(card, now: now)) }
}

/// What is current and what is from before: each part, the last good sync, and the retry.
struct StatusDetails: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let d = store.data, now = HomeLogic.now(Date())
        let fresh = HomeLogic.freshness(updated: d.updated, syncedWeeks: d.syncedWeeks, now: now)
        NavigationStack {
            ThemeList {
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
                } footer: { Note {
                    if let u = d.updated { Text("Utolsó sikeres frissítés: \(u.hu("MMMd HH:mm")). A korábbi adat a legutóbb letöltött változat.") }
                } }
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
