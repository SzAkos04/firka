import SwiftUI

struct TimetableView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    /// Sideways: the whole week (only this tab turns, see `Orientation`).
    @Environment(\.verticalSizeClass) private var vertical
    private var landscape: Bool { vertical == .compact }
    /// A day to open on (a timetable notification's); cleared once shown.
    @Binding var opening: Date?
    @State private var week = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: []).startOfWeek
    @State private var day = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: [])
    @State private var loader = TimetableLoad()
    private var lessons: [Lesson] { loader.lessons }
    private var loading: Bool { loader.loading }
    @AppStorage(Pref.timetableMonth) private var monthMode = false
    @State private var showHidden = false
    @State private var monthLessonDays = Set<Date>()
    @State private var opened = false
    @State private var autoSelected: Date?
    /// Why it opened on another day than today; shown while that day is still the one it picked.
    @State private var entryNote: String?
    @State private var path = NavigationPath()
    /// Where a step back into another week landed (its last known day), until that week has loaded.
    @State private var steppedBack: (week: Date, day: Date)?
    /// A day chosen on purpose (tapped, swiped to, linked, picked in the month): in a week with no lessons at all, that
    /// day is selected with its own state; the week arrows and "Ma" show the week's state instead (#107).
    @State private var picked = false
    @ScaledMetric(relativeTo: .headline) private var titleWidth = TimetableNav.titleWidth

    /// Days with real lessons: the cached this/next week plus the loaded one.
    private var lessonDays: Set<Date> { TimetableNav.lessonDays(store.data.lessons + lessons).union(monthLessonDays) }
    private var days: [Date] {
        TimetableNav.days(week: week, lessonDays: lessonDays, keep: kept)
    }
    /// The selected day's column, unless it is the break's free weekend day, chosen automatically (#106).
    private var kept: Date? { TimetableNav.kept(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks, picked: picked) }
    /// Where "Ma" leads and shows it the way it opened: a day picked there on purpose in a week with no lessons, or the
    /// break's weekend day picked as a column, looks different, so "Ma" can still bring the overview back (#113).
    private var atOverview: Bool {
        TimetableNav.isAtToday(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks)
            && !(picked && (weekEmpty || TimetableNav.kept(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks, picked: false) == nil))
    }
    /// The shown week loaded, with no lesson, school-calendar event or test in it: the week's state, nothing selected.
    private var weekEmpty: Bool {
        !loading && store.isLoaded(week: week) && !lessons.contains { $0.start.startOfWeek == week }
            && !store.data.tests.contains { $0.date.startOfWeek == week }
    }
    private var clock: Date { TimetableNav.entryClock(ProcessInfo.processInfo.environment, now: Date()) }
    /// Today, for "Ma", the strip and the notes.
    private var today: Date { clock.startOfDay }

    private func show(_ d: Date) {
        day = TimetableNav.openingDay(today: d, lessonDays: lessonDays, synced: store.data.syncedWeeks)
        week = day.startOfWeek
        picked = false
    }

    /// The asked day itself, even a Saturday: a lesson on it changed.
    private func openTimetable() {
        if opening != nil { openAsked(); return }
        var now = Date()
        #if DEBUG
        // UI tests: the clock at the first opening, and (FIRKA_TIMETABLE_RETURN_NOW) at any later one
        let env = ProcessInfo.processInfo.environment
        if let date = (opened ? env["FIRKA_TIMETABLE_RETURN_NOW"] : nil) ?? env["FIRKA_TIMETABLE_ENTRY_NOW"] {
            now = ISO8601DateFormatter().date(from: date) ?? now
        }
        #endif
        guard !opened || TimetableNav.reopensAutomatically(day: day, autoSelected: autoSelected, picked: picked) else {
            if day <= now.startOfDay { entryNote = nil }  // its day has come: nothing left to explain
            return
        }
        let initialDay = TimetableNav.entryDay(now: now, lessons: store.data.lessons + lessons, synced: store.data.syncedWeeks)
        show(initialDay)
        autoSelected = initialDay
        entryNote = TimetableNav.entryNote(now: now, shown: initialDay, lessons: store.data.lessons + lessons)
    }

    private func openAsked() {
        guard let d = opening else { return }
        opening = nil
        autoSelected = nil
        path = NavigationPath()
        day = d.startOfDay
        week = day.startOfWeek
        picked = true
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                // one picked day for both views: the month opens on the week's day, the week on the month's
                if landscape { landscapeWeek }
                else if monthMode { MonthTimetable(selected: $day, picked: $picked, lessonDays: $monthLessonDays) } else { weekView }
            }
            .toolbar(landscape ? .hidden : .automatic, for: .navigationBar)
            .toolbar(landscape ? .hidden : .automatic, for: .tabBar)
            .onChange(of: landscape) { if landscape { week = day.startOfWeek } }  // the selected day's week; back: the same day and view
            .onChange(of: monthMode) { if !monthMode { week = day.startOfWeek } }  // the day picked stays (a linked free Saturday too)
            .onAppear {
                openTimetable()
                opened = true
            }
            .onChange(of: opening) { if opened { openAsked() } }
            // back from the background with the timetable on screen (no onAppear): the evening rule again
            .onChange(of: phase) { if phase == .active && opened { openTimetable() } }
            .navigationTitle("Órarend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Nézet", selection: $monthMode) {
                        Text("Hét").tag(false)
                        Text("Hónap").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }
            }
            .navigationDestination(for: Lesson.self) { LessonDetail(lesson: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }  // from its lesson's page
            .safeAreaInset(edge: .bottom) { UndoHideBanner() }
        }
    }

    private var weekView: some View {
            VStack(spacing: 0) {
                // arrows by the title, not over the edge days (mis-taps); the fixed width keeps them still
                HStack(spacing: 4) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Előző hét").accessibilityIdentifier("previousWeek")
                    Text(TimetableNav.weekTitle(days.first!, days.last!)).font(.headline)  // the days shown (#106)
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                        .frame(minWidth: 0, maxWidth: titleWidth)  // fixed while it fits; never pushes the arrows off screen
                        .accessibilityIdentifier("weekTitle")
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Következő hét").accessibilityIdentifier("nextWeek")
                }
                .font(.title3.weight(.semibold))
                .padding(.bottom, 4)

                if let note = (day == autoSelected ? entryNote : nil)
                    ?? TimetableNav.weekendNote(today: today, shown: day, lessonDays: lessonDays, synced: store.data.syncedWeeks) {
                    Text(note).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.horizontal).padding(.bottom, 4).accessibilityIdentifier("entryNote")
                }

                let testDays = Set(store.data.tests.map { $0.date.startOfDay })
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { d in
                        DayButton(date: d, selected: d == day && (picked || !weekEmpty), today: d == today, hasTest: testDays.contains(d)) {
                            day = d
                            picked = true
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 10)  // room under the test dots before the strip's edge
                // swiping here changes the day; on the lesson rows it's the hide action
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    step(v.translation.width < 0 ? 1 : -1)
                })

                dayList
                    .contentMargins(.top, 8, for: .scrollContent)  // the strip is the header: no empty band under it
            }
            .background(Color(.systemGroupedBackground))  // one surface with the list
            .toolbar {
                Button("Ma") { show(today) }
                    .disabled(atOverview)
            }
            .task(id: week) { await load() }
            .onChange(of: store.data.updated) { Task { await load() } }
    }

    private var landscapeWeek: some View {
        // one rule for the columns and the title (#113b): a free weekend day picked upright is no school day sideways
        let landscapeDays = { (w: Date) in TimetableNav.days(week: w, lessonDays: lessonDays) }
        return WeekLandscape(week: week, today: today,
                      days: landscapeDays,
                      // the page's lessons as the grid gets them, hidden ones too (#116)
                      workingWeekend: { d in TimetableNav.isWorkingWeekend(d, lessonDays: lessonDays.union(TimetableNav.lessonDays(store.cachedLessons(week: d.startOfWeek)))) },
                      // the shown week as loaded; its neighbours as cached, to be seen while a swipe drags them in
                      lessons: { w in (w == week ? lessons : store.cachedLessons(week: w))
                          .filter { !$0.isEvent && $0.start.startOfWeek == w && !HiddenLessons.shared.isHidden($0) } },
                      title: TimetableNav.weekTitle(week, landscapeDays(week).last!),
                      atToday: TimetableNav.isAtToday(week: week, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks),
                      todayWeek: TimetableNav.openingDay(today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks).startOfWeek,
                      move: move, open: { path.append($0) },
                      // #174 a week that didn't load this time, shown from before: said, with the retry
                      stale: !loading && !store.isLoaded(week: week) && lessons.contains { !$0.isEvent && $0.start.startOfWeek == week }
                        ? { Task { await store.refresh(); await load() } } : nil) { w in
                if w != week || loading { ProgressView() }
                // #173 lessons there, all hidden: not a free week
                else if lessons.contains(where: { !$0.isEvent && $0.start.startOfWeek == week }) {
                    FreeTime(symbol: "eye.slash", title: "A hét minden óráját elrejtetted", detail: nil)
                } else { noLessons(weekLevel: true) }
            }
            .task(id: week) { await load() }
            .onChange(of: store.data.updated) { Task { await load() } }
    }

    /// Nothing to show (#107): the break's free weekend, a whole week, or one day without lessons, by what the downloaded
    /// timetable says (never a holiday's name, never the end of the downloaded weeks as a return date); or a week that
    /// didn't load.
    @ViewBuilder private func noLessons(weekLevel: Bool = false) -> some View {
        if store.isLoaded(week: week) {
            if !weekLevel && kept == nil {
                FreeTime(symbol: "sun.max", title: "Hétvége van", detail: aheadText(after: day))
            } else if weekLevel || (weekEmpty && !picked) {
                FreeTime(symbol: "calendar", title: "Ezen a héten nincs órád", detail: aheadText(after: week))
            } else {
                FreeTime(symbol: "calendar", title: "Ezen a napon nincs órád", detail: nil)
            }
        } else {
            ContentUnavailableView {
                Label("Nem sikerült betölteni", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                    .buttonStyle(.bordered).accessibilityIdentifier("timetableRetry")
            }
        }
    }

    private func aheadText(after date: Date) -> String? {
        store.ahead(after: date).flatMap { TimetableNav.saysAhead($0, today: today) ? Self.pastBreak($0) : nil }
    }

    /// #117 what is known past the free time: the next school day, or only how far the timetable is known.
    private static func pastBreak(_ ahead: TimetableNav.Ahead) -> String {
        switch ahead {
        case .lesson(let start): "Következő tanítási nap: \(TimetableNav.dayText(start))."
        case .searching: "A következő tanítási nap keresése…"
        case .unknown(let end): "Nincs több ismert órád. Az órarended \(TimetableNav.untilText(end)) érhető el."
        case .failed(let end): "Az órarended \(TimetableNav.untilText(end)) érhető el, a további heteket nem sikerült letölteni."
        case .onlyHidden: "A hátralévő óráidat elrejtetted."
        }
    }

    private var dayList: some View {
        let items = lessons.filter { $0.start.startOfDay == day }.sorted { $0.start < $1.start }
        let events = SchoolBreak.day(day, events: items.filter(\.isEvent), breaks: store.schoolBreaks)
        let noEvents = events.breaks.isEmpty && events.others.isEmpty
        let real = items.filter { !$0.isEvent }
        let hidden = real.filter(HiddenLessons.shared.isHidden)
        let shown = showHidden ? real : real.filter { !hidden.contains($0) }
        let tests = HomeLogic.dayTests(store.data.tests, lessons: real, shown: shown, day: day)  // #155 the hidden ones decide too
        return List {
            if let note = ListState.staleNote(failed: !loading && !store.isLoaded(week: week), isEmpty: real.isEmpty && noEvents && tests.rest.isEmpty) {
                staleRow(note)
            }
            DayEvents(breaks: events.breaks, others: events.others)
            // #249 the break's free weekend or week, KRÉTA listing nothing on this day: under its card still the next school
            // day (#107); a picked day has its card alone, as any other day of the break
            if items.isEmpty && !noEvents && tests.rest.isEmpty && store.isLoaded(week: week) && (kept == nil || (weekEmpty && !picked)) {
                Section { noLessons().listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            }
            ForEach(shown) { l in
                NavigationLink(value: l) {
                    TimelineView(.everyMinute) { ctx in LessonRow(lesson: l, active: l.isOn(at: ctx.date), test: tests.inLesson[l.id], hidden: hidden.contains(l)) }
                }
                    .accessibilityIdentifier("lessonRow")
                    .opacity(hidden.contains(l) ? 0.45 : 1)
                    .hideLessonActions(l)
            }
            HiddenFooter(count: hidden.count, showing: $showHidden)
            if !tests.rest.isEmpty {
                Section("Számonkérés") { ForEach(tests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } } }
            }
        }
        .overlay {
            if loading && items.isEmpty && noEvents { ProgressView() }
            else if real.isEmpty && noEvents && tests.rest.isEmpty { noLessons() }
        }
        .scrollContentBackground(.hidden)  // the strip's grey all the way down, also with nothing in the list
        .onChange(of: day) { showHidden = false }
        .refreshable { await store.refresh(); await load() }
    }

    /// Over cached lessons whose week didn't download: the note and a retry.
    private func staleRow(_ note: String) -> some View {
        HStack {
            Label(note, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.pending)
                .accessibilityIdentifier("timetableStale")
            Spacer()
            Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                .font(.footnote).buttonStyle(.borderless).accentAction().accessibilityIdentifier("timetableStaleRetry")
        }
    }

    private func move(_ weeks: Int) {
        (week, day) = TimetableNav.move(week: week, by: weeks, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks)
        picked = false
    }

    /// Swipe to the next/previous school day, crossing weeks.
    private func step(_ dir: Int) {
        let from = week
        (week, day) = TimetableNav.step(day: day, week: week, lessonDays: lessonDays, by: dir)
        picked = true
        steppedBack = dir < 0 && week != from ? (week, day) : nil
    }

    private func load() async {
        let asked = week
        // paged to another week meanwhile: its own load sets the list
        store.searchAhead(from: clock)  // past a break, the next school day (#117): once per sync, as on Home
        guard await loader.load({ await store.lessons(week: asked) }, stillShown: { asked == week }) != nil else { return }
        day = TimetableNav.landing(asked: steppedBack, week: week, day: day, lessonDays: lessonDays)  // a working Saturday found
        steppedBack = nil
    }
}

/// Calendar month: dots for lessons, tests, changes and school-calendar events; the chosen day's lessons below.
struct MonthTimetable: View {
    @Environment(AppStore.self) private var store
    @Binding var selected: Date
    /// A day tapped here is chosen on purpose (the week view keeps its column, #113); "Ma" and another month aren't.
    @Binding var picked: Bool
    @State private var month: Date

    @Binding var lessonDays: Set<Date>

    init(selected: Binding<Date>, picked: Binding<Bool>, lessonDays: Binding<Set<Date>>) {
        _lessonDays = lessonDays
        _selected = selected
        _picked = picked
        _month = State(initialValue: selected.wrappedValue.startOfMonth)
    }
    @State private var loader = MonthLoad()
    private var lessons: [Lesson] { loader.lessons }
    private var loading: Bool { loader.loading }
    @State private var showHidden = false

    /// The same today as the week view's.
    private var now: Date { TimetableNav.entryClock(ProcessInfo.processInfo.environment, now: Date()).startOfDay }
    private var days: [Date] { TimetableNav.monthDays(month) }
    private var leadingBlanks: Int { TimetableNav.leadingBlanks(month: month) }

    var body: some View {
        let byDay = Dictionary(grouping: lessons) { $0.start.startOfDay }
        let tests = Dictionary(grouping: store.data.tests) { $0.date.startOfDay }
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let breaks = store.schoolBreaks

        List {
            // no line through the calendar (#242); its dots' key in the card, under its last week (#243)
            Section {
                HStack {
                    Button { change(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Előző hónap")
                    Text(month.hu("yMMMM").capitalizedFirst).font(.headline).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
                    Button { change(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Következő hónap")
                }
                .buttonStyle(.borderless)
                .listRowSeparator(.hidden)

                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(Array(["H", "K", "Sz", "Cs", "P", "Szo", "V"].enumerated()), id: \.offset) { _, d in
                            Text(d).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // seven to a line
                    LazyVGrid(columns: cols, spacing: 6) {
                        // ids must not clash with the day cells' ids (dates), so blanks get negative numbers
                        ForEach(0..<leadingBlanks, id: \.self) { i in Color.clear.frame(height: 44).id(-1 - i) }
                        ForEach(days, id: \.self) { d in
                            DayCell(date: d, lessons: byDay[d] ?? [], hasTest: tests[d] != nil,
                                    selected: d == selected, today: d == now, schoolBreak: breaks.first { $0.contains(d) })
                                .onTapGesture { selected = d; picked = true }
                        }
                    }
                    .overlay(alignment: .topTrailing) { if loading { ProgressView().controlSize(.small) } }
                    .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                        guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                        change(v.translation.width < 0 ? 1 : -1)
                    })
                    MonthLegend()
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 14, trailing: 20))
            }

            let items = (byDay[selected] ?? []).sorted { $0.start < $1.start }
            let real = items.filter { !$0.isEvent }, hidden = real.filter(HiddenLessons.shared.isHidden)
            Section(selected.hu("MMMMd EEEE").capitalizedFirst) {
                let events = SchoolBreak.day(selected, events: items.filter(\.isEvent), breaks: breaks)
                let nothing = items.isEmpty && events.breaks.isEmpty && tests[selected] == nil
                let weekFailed = !loader.isLoading(week: selected.startOfWeek) && !store.isLoaded(week: selected.startOfWeek)
                if let note = ListState.staleNote(failed: weekFailed, isEmpty: nothing) {
                    HStack {
                        Label(note, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.pending)
                            .accessibilityIdentifier("timetableStale")
                        Spacer()
                        Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                            .font(.footnote).buttonStyle(.borderless).accentAction().accessibilityIdentifier("timetableStaleRetry")
                    }
                }
                DayEvents(breaks: events.breaks, others: events.others)
                let shown = showHidden ? real : real.filter { !hidden.contains($0) }
                let dayTests = HomeLogic.dayTests(tests[selected] ?? [], lessons: real, shown: shown, day: selected)
                ForEach(shown) { l in
                    NavigationLink(value: l) {
                        TimelineView(.everyMinute) { ctx in LessonRow(lesson: l, active: l.isOn(at: ctx.date), test: dayTests.inLesson[l.id], hidden: hidden.contains(l)) }
                    }
                        .opacity(hidden.contains(l) ? 0.45 : 1)
                        .hideLessonActions(l)
                }
                ForEach(dayTests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } }
                if nothing {
                    // the selected day's own week: another week still loading doesn't hold it
                    let weekLoading = loader.isLoading(week: selected.startOfWeek)
                    let failed = !weekLoading && !store.isLoaded(week: selected.startOfWeek)
                    HStack {
                        Text(weekLoading ? "Betöltés…" : failed ? "Nem sikerült betölteni" : "Nincs óra").foregroundStyle(.secondary)
                        if failed {
                            Spacer()
                            Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                                .accentAction().accessibilityIdentifier("timetableRetry")
                        }
                    }
                }
            }
            HiddenFooter(count: hidden.count, showing: $showHidden)
        }
        .toolbar {
            // where the week view's "Ma" leads too: on a free weekend, the next school day
            let opening = TimetableNav.openingDay(today: now, lessonDays: TimetableNav.lessonDays(store.data.lessons + lessons),
                                                   synced: store.data.syncedWeeks)
            Button("Ma") { month = opening.startOfMonth; selected = opening; picked = false }
                .disabled(month == opening.startOfMonth && selected == opening)
        }
        .refreshable { await store.refresh(); await load() }
        .task(id: month) { await load() }
        .onChange(of: store.data.updated) { Task { await load() } }
        .onChange(of: selected) {
            showHidden = false
            if selected.startOfMonth != month { month = selected.startOfMonth }  // picked from outside (a notification)
        }
    }

    private func change(_ dir: Int) {
        month = Calendar.hu.date(byAdding: .month, value: dir, to: month)!
        selected = month == now.startOfMonth ? now : month
        picked = false
    }

    /// The month's weeks through the same per-week cache the week view uses: the cache at once, each download as it
    /// answers (a slow week doesn't hold the others).
    private func load() async {
        let month = self.month, account = AppStore.account  // a reload after a sync isn't cancelled when paging on
        let end = Calendar.hu.date(byAdding: .month, value: 1, to: month)!
        let weeks = stride(from: 0, to: 6, by: 1).map { month.startOfWeek.adding(days: 7 * $0) }.filter { $0 < end }
        let store = self.store
        await loader.load(month: month, asOf: store.data.updated, weeks: weeks, seed: store.cachedLessons(week:), fetch: { await store.lessons(week: $0) },
                          stillShown: { month == self.month && AppStore.account == account })  // paged on, or logged out
        if month == self.month { lessonDays = TimetableNav.lessonDays(lessons.filter { $0.start >= month && $0.start < end }) }
    }
}

private struct DayCell: View {
    let date: Date
    let lessons: [Lesson]
    let hasTest: Bool
    let selected: Bool
    let today: Bool
    /// The break it's in: its band runs behind the days instead of a dot on each (#247).
    let schoolBreak: SchoolBreak?

    var body: some View {
        let real = lessons.filter { !$0.isEvent && !HiddenLessons.shared.isHidden($0) }
        let changed = real.contains { $0.cancelled || $0.substitute != nil }
        // the break's own daily event is the band; another one that day keeps its dot
        let events = SchoolBreak.day(date, events: lessons.filter(\.isEvent), breaks: schoolBreak.map { [$0] } ?? []).others
        VStack(spacing: 3) {
            Text(date.hu("d"))
                .font(.callout.monospacedDigit().weight(today && selected ? .bold : .regular))
                .lineLimit(1).minimumScaleFactor(0.3)  // the largest text shrinks into the circle
                .frame(width: 32, height: 32)
                // #245 the picked day is filled, today only outlined unless it's the picked one
                .background { if selected { Circle().fill(Color.accent) } else if today { Circle().strokeBorder(Color.accent, lineWidth: 1.5) } }
                .foregroundStyle(selected ? Color(.systemBackground) : today || !real.isEmpty || schoolBreak != nil ? .primary : .secondary)
                .frame(maxWidth: .infinity)
                .background { if let b = schoolBreak { band(b) } }
            HStack(spacing: 3) {
                if !real.isEmpty { Dot(color: .accent) }
                if hasTest { Dot(color: .red) }
                if changed { Dot(color: .orange) }
                if !events.isEmpty { Dot(color: .purple) }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["\(date.hu("MMMMd"))", today ? "ma" : nil, "\(real.count) óra", hasTest ? "dolgozat" : nil, changed ? "változás" : nil, schoolBreak?.title]
            .compactMap { $0 }.joined(separator: ", ") + events.map { ", " + $0.eventTitle }.joined())
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("monthDay")
    }

    /// Its piece of the break's band, one with its neighbours'; round only where the break is known to start or end.
    private func band(_ b: SchoolBreak) -> some View {
        let left: CGFloat = b.startKnown && date == b.start ? 18 : 0, right: CGFloat = b.endKnown && date == b.last ? 18 : 0
        return UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right)
            .fill(Color.breakBand)
            .frame(height: 36)
    }
}

private struct Dot: View {
    let color: Color
    var size = 5.0
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

/// The month's dots, centred in the calendar's card; two by two or one under the other when larger text needs it.
private struct MonthLegend: View {
    @ScaledMetric(relativeTo: .caption) private var dot = 5.0
    private let items: [(Color, String)] = [(.accent, "Óra"), (.red, "Dolgozat"), (.orange, "Változás"), (.purple, "Esemény")]

    var body: some View {
        let item = { (i: Int) in HStack(spacing: 5) { Dot(color: items[i].0, size: dot); Text(items[i].1).lineLimit(1) }.fixedSize() }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { ForEach(0..<4, id: \.self) { item($0) } }
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 4) {
                GridRow { item(0); item(1) }
                GridRow { item(2); item(3) }
            }
            VStack(alignment: .leading, spacing: 4) { ForEach(0..<4, id: \.self) { item($0) } }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // two by two at most, not a screen of its own
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("monthLegend")
    }
}

/// A free day, week or weekend: a small accent symbol, what it is, and what the loaded timetable says (#107).
private struct FreeTime: View {
    let symbol: String
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title).foregroundStyle(Color.accent).padding(.bottom, 4).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("timetableFree")
    }
}

/// A day in the week strip: filled circle when chosen (green if today), light green for today, red dot for a test.
private struct DayButton: View {
    let date: Date
    let selected: Bool
    let today: Bool
    let hasTest: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(date.dayLetter)
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(.secondary)
                Text(date.hu("d"))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.4)  // the largest text shrinks into the circle instead of "…"
                    .foregroundStyle(selected ? Color(.systemBackground) : today ? Color.accent : .primary)  // white would vanish on the dark-mode lime circle
                    .frame(width: 36, height: 36)
                    .background {
                        if selected { Circle().fill(today ? Color.accent : .primary) }
                        else if today { Circle().fill(Color.accent.opacity(0.18)) }
                    }
                Circle()
                    .fill(hasTest ? Color.red : .clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.hu("MMMMd EEEE"))\(today ? ", ma" : "")\(hasTest ? ", számonkérés" : "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day")
    }
}
