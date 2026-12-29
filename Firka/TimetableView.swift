import SwiftUI

struct TimetableView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var phase
    /// Sideways: the whole week (only this tab turns, see `Orientation`).
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.horizontalSizeClass) private var horizontal
    /// iPhone Duo's inner display: a day or the month in the left half; the whole week has all of it.
    private var open: Bool { Halves.fit(horizontal, vertical) }
    /// How far left of the bar's middle the left half's is, where the whole week keeps its switch and title too: off the fold.
    @State private var aside: CGFloat = 0
    private var landscape: Bool { vertical == .compact }
    /// A day to open on (a timetable notification's); cleared once shown.
    @Binding var opening: Date?
    @State private var week = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: []).startOfWeek
    @State private var day = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: [])
    @State private var loader = TimetableLoad()
    /// The week `loader`'s lessons are of.
    @State private var landed: Date?
    /// The shown week's: until its load has landed, what is at hand of it.
    private var lessons: [Lesson] {
        let loaded = landed == week ? loader.lessons : []
        return loaded.isEmpty ? store.cachedLessons(week: week) : loaded
    }
    private var loading: Bool { landed != week || loader.loading }
    /// Nothing is known of the week yet.
    private func awaited(_ w: Date) -> Bool { !store.isLoaded(week: w) && (w != week || loading) }
    /// What a week still loading is drawn like.
    private var usual: [Lesson] { store.data.lessons.filter { !HiddenLessons.shared.isHidden($0) } }
    @AppStorage(Pref.timetableMonth) private var monthMode = false
    /// The week view as the whole week on one screen (`weekPages`), not the day list.
    @State private var overview = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Its columns hold no accessibility sizes: the day list then.
    private var wholeWeek: Bool { overview && !typeSize.isAccessibilitySize }
    /// The minute the break row was last worked out for.
    @State private var minute = Date()
    @State private var showHidden = false
    @State private var monthLessonDays = Set<Date>()
    @State private var opened = false
    @State private var autoSelected: Date?
    /// Why it opened on another day than today; shown while that day is still the one it picked.
    @State private var entryNote: String?
    @State private var path = NavigationPath()
    @State private var month = MonthLoad()
    @State private var monthRetries = 0
    /// Where a step back into another week landed (its last known day), until that week has loaded.
    @State private var steppedBack: (week: Date, day: Date)?
    /// A day chosen on purpose (tapped, swiped to, linked, picked in the month): in a week with no lessons at all, that
    /// day is selected with its own state; the week arrows and "Ma" show the week's state instead.
    @State private var picked = false
    @ScaledMetric(relativeTo: .headline) private var titleWidth = TimetableNav.titleWidth

    /// Days with real lessons: the cached this/next week plus the loaded one.
    private var lessonDays: Set<Date> { TimetableNav.lessonDays(store.data.lessons + lessons).union(monthLessonDays) }
    private var days: [Date] {
        TimetableNav.days(week: week, lessonDays: lessonDays, keep: kept)
    }
    /// The selected day's column, unless it is the break's free weekend day, chosen automatically.
    private var kept: Date? { TimetableNav.kept(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks, picked: picked) }
    /// Where "Ma" leads and shows it the way it opened: a day picked there on purpose in a week with no lessons, or the
    /// break's weekend day picked as a column, looks different, so "Ma" can still bring the overview back.
    private var atOverview: Bool {
        let lessonDays = lessonDays  // worked out once
        return TimetableNav.isAtToday(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks)
            && !(picked && (weekEmpty || TimetableNav.kept(day: day, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks, picked: false) == nil))
    }
    /// The shown week loaded, with no lesson, school-calendar event or test in it: the week's state, nothing selected.
    private var weekEmpty: Bool {
        store.isLoaded(week: week) && !lessons.contains { $0.start.startOfWeek == week }
            && !store.data.tests.contains { $0.date.startOfWeek == week }
    }
    private var clock: Date { TimetableNav.entryClock(now: Date()) }
    /// Today, for "Ma", the strip and the notes.
    private var today: Date { clock.startOfDay }

    private func show(_ d: Date) {
        day = TimetableNav.openingDay(today: d, lessonDays: lessonDays, synced: store.data.syncedWeeks)
        week = day.startOfWeek
        picked = false
    }

    /// Opens on the asked day, else by the day's rules, unless a day was picked.
    private func openTimetable() {
        if opening != nil { openAsked(); return }
        let now = TimetableNav.entryClock(now: Date(), returning: opened)
        guard !opened || TimetableNav.reopensAutomatically(day: day, autoSelected: autoSelected, picked: picked) else {
            if day <= now.startOfDay { entryNote = nil }  // its day has come: nothing left to explain
            return
        }
        let initialDay = TimetableNav.entryDay(now: now, lessons: store.data.lessons + lessons, synced: store.data.syncedWeeks)
        show(initialDay)
        autoSelected = initialDay
        entryNote = TimetableNav.entryNote(now: now, shown: initialDay, lessons: store.data.lessons + lessons)
    }

    /// The asked day itself, even a Saturday: a lesson on it changed.
    private func openAsked() {
        guard let d = opening else { return }
        opening = nil
        autoSelected = nil
        path = NavigationPath()
        overview = false  // the asked day's list
        day = d.startOfDay
        week = day.startOfWeek
        picked = true
    }

    var body: some View {
        let weekAlone = wholeWeek && !monthMode
        HalvesView(path: $path, shown: beside.map { AnyHashable($0.occurrence) }, returns: monthMode, on: !weekAlone) { two in
            ZStack {
                // one picked day for both views: the month opens on the week's day, the week on the month's
                // the views cross-fade, one over the other: the upper one comes and goes, what is under it stays as it is
                if landscape { weekPages(upright: false) }
                else if monthMode {
                    MonthTimetable(selected: $day, picked: $picked, lessonDays: $monthLessonDays, loader: month, whole: !two, retries: monthRetries).environment(\.posterTop, PosterTop(color: Plakat.plan))
                        .zIndex(2).transition(.opacity)
                }
                else if wholeWeek { weekPages(upright: true).environment(\.posterTop, PosterTop(color: Plakat.plan, fixed: true)).zIndex(1).transition(.opacity) }
                else {
                    weekView.environment(\.posterTop, PosterTop(color: Plakat.plan, fixed: true))
                        .transition(AsymmetricTransition(insertion: .identity, removal: Stays()))
                }
            }
            .animation(landscape ? nil : .easeInOut(duration: 0.22), value: monthMode)
            .animation(landscape ? nil : .easeInOut(duration: 0.22), value: wholeWeek)
            .toolbar(landscape ? .hidden : .automatic, for: .navigationBar)
            .toolbar(landscape ? .hidden : .automatic, for: .tabBar)
            .onChange(of: landscape) { if landscape { week = day.startOfWeek } }  // the selected day's week; back: the same day and view
            // with the pick, not when the month closes: the whole week opens on the week it is given first, and stays there
            .onChange(of: day) { if monthMode { week = day.startOfWeek } }
            .onChange(of: monthMode) { if !monthMode { week = day.startOfWeek } }  // the day picked stays (a linked free Saturday too)
            .onAppear {
                openTimetable()
                opened = true
            }
            .onChange(of: opening) { if opened { openAsked() } }
            // in two halves another day's lesson doesn't stay beside this one; nor does one stay over the whole week
            .onChange(of: day) { if two { path = NavigationPath() } }
            .onChange(of: [monthMode, overview]) { if open { path = NavigationPath() } }
            // back from the background with the timetable on screen (no onAppear): the evening rule again
            .onChange(of: phase) { if phase == .active && opened { openTimetable() } }
            .navigationTitle("Órarend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Group {
                        if theme == .plakat {
                            Plakat.ViewSwitch(month: $monthMode)
                        } else {
                            Picker("Nézet", selection: $monthMode) {
                                Text("Hét").tag(false)
                                Text("Hónap").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 170)
                        }
                    }
                    .padding(.trailing, weekAlone ? 2 * aside : 0)
                }
                // in the month too, where it leads to the whole week: without it the bar would move as the views change
                if !typeSize.isAccessibilitySize {
                    ToolbarItem(placement: .topBarLeading) {
                        let list = overview && !monthMode
                        Button { (overview, monthMode) = (!list, false) } label: { Image(systemName: list ? "list.bullet" : "rectangle.split.3x1") }
                            .accessibilityLabel(list ? "Napi nézet" : "Egész hét")
                            .accessibilityIdentifier("weekOverview")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { UndoHideBanner() }
        } other: {
            if monthMode {
                MonthDayPage(day: day, loader: month) { await store.refresh(); monthRetries += 1 }
            } else if let lesson = beside {
                LessonDetail(lesson: lesson).environment(\.besideRow, true).id(lesson.occurrence)
            } else {
                Color.clear.themedPage().environment(\.posterTop, PosterTop())
            }
        }
        // iOS's bars at the side: it lies open on its side, the fold from top to bottom
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing > 0 ? $0.size.width / 2 - ($0.size.width + $0.safeAreaInsets.trailing) / 4 : 0 } action: { aside = $0 }
    }

    /// The day's lesson shown beside it until one is picked.
    private var beside: Lesson? {
        guard open, !monthMode else { return nil }
        return TimetableNav.beside(lessons.filter { $0.start.startOfDay == day && !$0.isEvent && !HiddenLessons.shared.isHidden($0) }.sorted { $0.start < $1.start },
                                   now: TimetableNav.entryClock(now: minute))
    }

    private var weekView: some View {
        let days = days, nothingPicked = weekEmpty && !picked  // worked out once, not for each day
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                // arrows by the title, not over the edge days (mis-taps); the fixed width keeps them still
                HStack(spacing: 4) {
                    WeekArrow(forward: false) { move(-1) }
                    Text(TimetableNav.weekTitle(days.first!, days.last!)).themeFont(theme.style.week.size, theme.style.week.weight, as: .headline)  // the days shown
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                        .frame(minWidth: 0, maxWidth: titleWidth)  // fixed while it fits; never pushes the arrows off screen
                        .accessibilityIdentifier("weekTitle")
                    WeekArrow(forward: true) { move(1) }
                }
                .font(.title3.weight(.semibold))
                .padding(.bottom, 4)

                if let note = (day == autoSelected ? entryNote : nil)
                    ?? TimetableNav.weekendNote(today: today, shown: day, lessonDays: lessonDays, synced: store.data.syncedWeeks) {
                    Text(note).font(.footnote).foregroundStyle(theme.style.onStrip ?? theme.style.second).multilineTextAlignment(.center)
                        .padding(.horizontal).padding(.bottom, 4).accessibilityIdentifier("entryNote")
                }

                let testDays = Set(store.data.tests.map { $0.date.startOfDay })
                let load = theme == .merleg ? DayContent.load(lessons, tests: testLessons(week: week), isHidden: HiddenLessons.shared.isHidden, now: TimetableNav.entryClock(now: minute)) : nil
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { d in
                        DayButton(date: d, selected: d == day && !nothingPicked, today: d == today, hasTest: testDays.contains(d), load: load.map { $0[d] ?? [] }) {
                            day = d
                            picked = true
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, theme == .plakat ? 14 : 10)  // room under the test dots before the strip's edge
                // swiping here changes the day; on the lesson rows it's the hide action
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    step(v.translation.width < 0 ? 1 : -1)
                })
            }
            .foregroundStyle(theme.style.onStrip ?? .primary)
            .background { StripGroundSlot().ignoresSafeArea(edges: .top) }

            dayList
                .contentMargins(.top, theme == .plakat ? 16 : 8, for: .scrollContent)  // the strip is the header: no empty band under it
        }
        .themedGround()  // one surface with the list
        .toolbar {
            Button("Ma") { show(today) }
                .disabled(atOverview)
        }
        .task(id: week) { await load() }
        .onChange(of: store.data.updated) { Task { await load() } }
        // on every minute: the break row comes, counts down and goes by itself (a TimelineView around the list, whose rows
        // have their own, never stops updating)
        .task {
            while !Task.isCancelled {
                minute = Date()
                try? await Task.sleep(for: .seconds(60 - minute.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)))
            }
        }
    }

    /// The whole week, sideways or upright.
    private func weekPages(upright: Bool) -> some View {
        // one rule for the columns and the title: a free weekend day picked upright is no school day sideways
        let lessonDays = lessonDays  // worked out once, not for each page and day
        let breaks = store.schoolBreaks
        let landscapeDays = { (w: Date) in TimetableNav.days(week: w, lessonDays: lessonDays) }
        return WeekLandscape(week: week, today: today,
                      days: landscapeDays,
                      // the page's lessons as the grid gets them, hidden ones too
                      workingWeekend: { d in TimetableNav.isWorkingWeekend(d, lessonDays: lessonDays.union(TimetableNav.lessonDays(store.cachedLessons(week: d.startOfWeek)))) },
                      // the shown week as loaded; its neighbours as cached, to be seen while a swipe drags them in
                      lessons: { w in (w == week ? lessons : store.cachedLessons(week: w))
                          .filter { !$0.isEvent && $0.start.startOfWeek == w && !HiddenLessons.shared.isHidden($0) } },
                      title: TimetableNav.weekTitle(week, landscapeDays(week).last!),
                      atToday: TimetableNav.isAtToday(week: week, today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks),
                      todayWeek: TimetableNav.openingDay(today: today, lessonDays: lessonDays, synced: store.data.syncedWeeks).startOfWeek,
                      move: move, open: { path.append($0) },
                      skeleton: { w in awaited(w) ? Skeleton.week(w, like: usual) : [] },
                      // a week that didn't load this time, shown from before: said, with the retry
                      stale: !loading && !store.isLoaded(week: week) && lessons.contains { !$0.isEvent && $0.start.startOfWeek == week }
                        ? { Task { await retry() } } : nil,
                      reasons: { d in SchoolBreak.reasons(d, in: d.startOfWeek == week ? lessons : store.cachedLessons(week: d.startOfWeek), breaks: breaks) },
                      upright: upright ? { testLessons(week: $0) } : nil, aside: upright ? aside : 0) { emptyWeek($0, upright: upright) }
            .task(id: week) { await load() }
            .onChange(of: store.data.updated) { Task { await load() } }
    }

    /// A week page without lessons to draw.
    @ViewBuilder private func emptyWeek(_ w: Date, upright: Bool) -> some View {
        // lessons there, all hidden: not a free week
        if (w == week ? lessons : store.cachedLessons(week: w)).contains(where: { !$0.isEvent && $0.start.startOfWeek == w }) {
            FreeTime(symbol: "eye.slash", title: "A hét minden óráját elrejtetted", detail: nil)
        } else if upright, store.isLoaded(week: w), let b = schoolBreak(in: w) {
            // named, as the day list and the month name it
            let detail: [String] = [b.range, aheadText(after: w)].compactMap { $0 }
            FreeTime(symbol: b.symbol, title: b.title, detail: detail.isEmpty ? nil : detail.joined(separator: "\n"))
        } else { noLessons(in: w) }
    }

    private func schoolBreak(in week: Date) -> SchoolBreak? {
        let days = (0..<7).map { week.adding(days: $0) }
        return store.schoolBreaks.first { b in days.contains(where: b.contains) }
    }

    /// A week's lessons with a test, by KRÉTA's link or by the rule every list uses (hidden ones decide too).
    private func testLessons(week w: Date) -> Set<Lesson.Occurrence> {
        HomeLogic.testLessons(store.data.tests, lessons: w == week ? lessons : store.cachedLessons(week: w))
    }

    /// Nothing to show: the break's free weekend, a whole week, or one day without lessons, by what the downloaded
    /// timetable says (never a holiday's name, never the end of the downloaded weeks as a return date); or a week that
    /// didn't load. `whole`: said of that week, whichever day is picked.
    @ViewBuilder private func noLessons(in whole: Date? = nil) -> some View {
        if store.isLoaded(week: whole ?? week) {
            if whole == nil && kept == nil {
                FreeTime(symbol: "sun.max", title: "Hétvége van", detail: aheadText(after: day))
            } else if whole != nil || (weekEmpty && !picked) {
                FreeTime(symbol: "calendar", title: "Ezen a héten nincs órád", detail: aheadText(after: whole ?? week))
            } else {
                FreeTime(symbol: "calendar", title: "Ezen a napon nincs órád", detail: nil)
            }
        } else {
            ContentUnavailableView {
                Label("Nem sikerült betölteni", systemImage: ListState.failedSymbol)
            } actions: {
                Button("Újrapróbálás") { Task { await retry() } }
                    .buttonStyle(.bordered).accessibilityIdentifier("timetableRetry")
            }
        }
    }

    private func aheadText(after date: Date) -> String? {
        store.ahead(after: date).flatMap { TimetableNav.saysAhead($0, today: today) ? Self.pastBreak($0) : nil }
    }

    /// what is known past the free time: the next school day, or only how far the timetable is known.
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
        let tests = HomeLogic.dayTests(store.data.tests, lessons: real, shown: shown, day: day)  // the hidden ones decide too
        let now = TimetableNav.entryClock(now: minute)
        let pause = day != now.startOfDay ? nil : HomeLogic.pause(real, now: now,
            freshness: HomeLogic.freshness(updated: store.data.updated, syncedWeeks: store.data.syncedWeeks, now: now),
            isHidden: HiddenLessons.shared.isHidden)
        let at = pause == nil ? nil : shown.first { $0.start > now }?.id  // the present moment: over the first row still to start
        let waits = awaited(week) && items.isEmpty && noEvents
        return ThemeList {
            if let note = ListState.staleNote(failed: !loading && !store.isLoaded(week: week), isEmpty: real.isEmpty && noEvents && tests.rest.isEmpty) {
                TimetableStaleRow(note: note) { Task { await retry() } }
            }
            DayEvents(breaks: events.breaks, others: events.others)
            // the break's free weekend or week, KRÉTA listing nothing on this day: under its card still the next school
            // day; a picked day has its card alone, as any other day of the break
            if items.isEmpty && !noEvents && tests.rest.isEmpty && store.isLoaded(week: week) && (kept == nil || (weekEmpty && !picked)) {
                Section { noLessons().listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            }
            if waits { SkeletonLessons(day: day, known: usual) }
            ForEach(shown) { l in
                if l.id == at, let pause {
                    BreakRow(pause: pause, now: now, rail: .rest(in: shown, until: pause.lesson, now: now))
                }
                DayLessonRow(lesson: l, next: shown.after(l), test: tests.inLesson[l.id], hidden: hidden.contains(l)).accessibilityIdentifier("lessonRow")
            }
            HiddenFooter(count: hidden.count, showing: $showHidden)
            if !tests.rest.isEmpty {
                Section("Számonkérés") { ForEach(tests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } } }
            }
        }
        .overlay {
            if !waits && real.isEmpty && noEvents && tests.rest.isEmpty { noLessons() }
        }
        .onChange(of: day) { showHidden = false }
        .refreshable { await retry() }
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

    private func retry() async { await store.refresh(); await load() }

    private func load() async {
        let asked = week
        store.searchAhead(from: clock)  // past a break, the next school day: once per sync, as on Home
        // paged to another week meanwhile: its own load sets the list
        guard await loader.load({ await store.lessons(week: asked) }, stillShown: { asked == week }) != nil else { return }
        landed = asked
        day = TimetableNav.landing(asked: steppedBack, week: week, day: day, lessonDays: lessonDays)  // a working Saturday found
        steppedBack = nil
    }
}

/// Taken out, but seen until the view that comes over it has faded in.
private struct Stays: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View { content.opacity(phase == .didDisappear ? 0.999 : 1) }
}

/// The previous or the next week, upright and sideways.
struct WeekArrow: View {
    let forward: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: forward ? "chevron.right" : "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel(forward ? "Következő hét" : "Előző hét").accessibilityIdentifier(forward ? "nextWeek" : "previousWeek")
    }
}

/// Over cached lessons whose week didn't download: the note and a retry.
private struct TimetableStaleRow: View {
    let note: String
    let retry: () -> Void

    var body: some View {
        HStack {
            Label(note, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.pending)
                .accessibilityIdentifier("timetableStale")
            Spacer()
            Button("Újrapróbálás", action: retry)
                .font(.footnote).buttonStyle(.borderless).accentAction().accessibilityIdentifier("timetableStaleRetry")
        }
    }
}

/// The break running now, between today's lessons.
private struct BreakRow: View {
    let pause: HomeLogic.Card
    let now: Date
    /// The lesson before it, with the time to the next one.
    let rail: LessonContent.Rail?
    /// The lesson rows' number circle: the text starts where their names do.
    @ScaledMetric(relativeTo: .headline) private var circle = 28.0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    var body: some View {
        let text = "\(pause.kind == .free ? "Lyukasóra" : "Szünet") · még \(HomeLogic.duration(until: pause.lesson.start, now: now))"
        Group {
            if theme == .negyvenot {
                Negyvenot.BreakRow(text: text, rail: rail)
            } else {
                Text(text)
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.second)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, typeSize.isAccessibilitySize ? 0 : circle + (theme.style.fullRows ? 23 : 12))
            }
        }
        .rulerRow()
        .accessibilityIdentifier("breakRow")
    }
}

/// A day's lesson, in the week and the month alike: a hidden one shown again is faded.
private struct DayLessonRow: View {
    let lesson: Lesson
    /// The one shown after it.
    var next: Lesson?
    let test: AnnouncedTest?
    let hidden: Bool

    var body: some View {
        NavigationLink(value: lesson) {
            TimelineView(.everyMinute) { ctx in
                let now = TimetableNav.entryClock(now: ctx.date)
                LessonRow(lesson: lesson, active: lesson.isOn(at: now), test: test, hidden: hidden, rail: .init(lesson, next: next, now: now))
            }
        }
        .opens(lesson.occurrence, block: true)  // first: a row keeps its innermost background
        .rulerRow(full: true)
        .plainRowLink(full: true)
        .opacity(hidden ? 0.45 : 1)
        .hideLessonActions(lesson)
    }
}

private extension [Lesson] {
    func after(_ l: Lesson) -> Lesson? { firstIndex(of: l).flatMap { $0 + 1 < count ? self[$0 + 1] : nil } }
}

/// Calendar month: dots for lessons, tests, changes and school-calendar events; the chosen day's lessons below.
struct MonthTimetable: View {
    @Environment(\.theme) private var theme
    @Environment(AppStore.self) private var store
    @Binding var selected: Date
    /// A day tapped here is chosen on purpose (the week view keeps its column); "Ma" and another month aren't.
    @Binding var picked: Bool
    @Binding var lessonDays: Set<Date>
    @State private var month: Date
    let loader: MonthLoad
    /// The picked day's lessons are under the calendar; else beside it (`MonthDayPage`).
    let whole: Bool
    /// Changes as the page beside it asks for the weeks that failed.
    let retries: Int
    private var lessons: [Lesson] { loader.lessons }
    /// A week of it that nothing is known of yet; one at hand is only looked up again.
    private func awaited(_ day: Date) -> Bool { loader.isLoading(week: day.startOfWeek) && !store.isLoaded(week: day.startOfWeek) }

    init(selected: Binding<Date>, picked: Binding<Bool>, lessonDays: Binding<Set<Date>>, loader: MonthLoad, whole: Bool, retries: Int) {
        (self.loader, self.whole, self.retries) = (loader, whole, retries)
        _lessonDays = lessonDays
        _selected = selected
        _picked = picked
        _month = State(initialValue: selected.wrappedValue.startOfMonth)
    }

    /// The same today as the week view's.
    private var now: Date { TimetableNav.entryClock(now: Date()).startOfDay }
    private var days: [Date] { TimetableNav.monthDays(month) }
    private var leadingBlanks: Int { TimetableNav.leadingBlanks(month: month) }

    var body: some View {
        let byDay = Dictionary(grouping: lessons) { $0.start.startOfDay }
        let tests = Dictionary(grouping: store.data.tests) { $0.date.startOfDay }
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let breaks = store.schoolBreaks

        ThemeList {
            // no line through the calendar; its dots' key in the card, under its last week
            Section {
                HStack {
                    Button { change(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Előző hónap")
                    Text(month.hu("yMMMM").capitalizedFirst).themeFont(18, .bold, as: .headline, limit: 1.5).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
                    Button { change(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Következő hónap")
                }
                .buttonStyle(.borderless)
                .listRowSeparator(.hidden)

                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            Text(month.startOfWeek.adding(days: i).dayLetter).font(.caption).foregroundStyle(.second).frame(maxWidth: .infinity)
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // seven to a line
                    LazyVGrid(columns: cols, spacing: 6) {
                        // ids must not clash with the day cells' ids (dates), so blanks get negative numbers
                        ForEach(0..<leadingBlanks, id: \.self) { i in Color.clear.frame(height: 44).id(-1 - i) }
                        ForEach(days, id: \.self) { d in
                            DayCell(date: d, lessons: byDay[d] ?? [], hasTest: tests[d] != nil,
                                    selected: d == selected, today: d == now, schoolBreak: breaks.first { $0.contains(d) },
                                    awaited: awaited(d), loaded: store.isLoaded(week: d.startOfWeek))
                                .onTapGesture { selected = d; picked = true }
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                        guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                        change(v.translation.width < 0 ? 1 : -1)
                    })
                    MonthLegend()
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: theme.style.fullRows ? 14 : 0, leading: 20, bottom: 14, trailing: 20))
            }

            if whole { MonthDay(day: selected, loader: loader, retry: retry) }
        }
        .toolbar {
            // where the week view's "Ma" leads too: on a free weekend, the next school day
            let opening = TimetableNav.openingDay(today: now, lessonDays: TimetableNav.lessonDays(store.data.lessons + lessons),
                                                   synced: store.data.syncedWeeks)
            Button("Ma") { month = opening.startOfMonth; selected = opening; picked = false }
                .disabled(month == opening.startOfMonth && selected == opening)
        }
        .refreshable { await retry() }
        .task(id: month) { await load() }
        .onChange(of: store.data.updated) { Task { await load() } }
        .onChange(of: retries) { Task { await load() } }
        .onChange(of: selected) {
            if selected.startOfMonth != month { month = selected.startOfMonth }  // picked from outside (a notification)
        }
    }

    private func change(_ dir: Int) {
        month = Calendar.hu.date(byAdding: .month, value: dir, to: month)!
        selected = month == now.startOfMonth ? now : month
        picked = false
    }

    private func retry() async { await store.refresh(); await load() }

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

/// The picked day in the month: its lessons, under the calendar or beside it.
private struct MonthDay: View {
    let day: Date
    let loader: MonthLoad
    var named = true
    let retry: () async -> Void
    static func name(_ day: Date) -> String { day.hu("MMMMd EEEE").capitalizedFirst }
    @Environment(AppStore.self) private var store
    @State private var showHidden = false
    private func awaited(_ day: Date) -> Bool { loader.isLoading(week: day.startOfWeek) && !store.isLoaded(week: day.startOfWeek) }

    var body: some View {
        let tests = store.data.tests.filter { $0.date.startOfDay == day }
        let items = loader.lessons.filter { $0.start.startOfDay == day }.sorted { $0.start < $1.start }
        let real = items.filter { !$0.isEvent }, hidden = real.filter(HiddenLessons.shared.isHidden)
        Section {
            let events = SchoolBreak.day(day, events: items.filter(\.isEvent), breaks: store.schoolBreaks)
            let nothing = items.isEmpty && events.breaks.isEmpty && tests.isEmpty
            // the day's own week: another week still loading doesn't hold it
            let weekFailed = !loader.isLoading(week: day.startOfWeek) && !store.isLoaded(week: day.startOfWeek)
            if let note = ListState.staleNote(failed: weekFailed, isEmpty: nothing) {
                TimetableStaleRow(note: note) { Task { await retry() } }
            }
            DayEvents(breaks: events.breaks, others: events.others)
            let shown = showHidden ? real : real.filter { !hidden.contains($0) }
            let dayTests = HomeLogic.dayTests(tests, lessons: real, shown: shown, day: day)
            ForEach(shown) { l in
                DayLessonRow(lesson: l, next: shown.after(l), test: dayTests.inLesson[l.id], hidden: hidden.contains(l))
            }
            ForEach(dayTests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } }
            if nothing && awaited(day) {
                SkeletonLessons(day: day, known: store.data.lessons.filter { !HiddenLessons.shared.isHidden($0) })
            } else if nothing {
                HStack {
                    Text(weekFailed ? "Nem sikerült betölteni" : "Nincs óra").foregroundStyle(.second)
                    if weekFailed {
                        Spacer()
                        Button("Újrapróbálás") { Task { await retry() } }
                            .accentAction().accessibilityIdentifier("timetableRetry")
                    }
                }
            }
        } header: {
            if named { Text(Self.name(day)) }
        }
        HiddenFooter(count: hidden.count, showing: $showHidden)
            .onChange(of: day) { showHidden = false }
    }
}

/// Beside the month: the picked day as a page of its own, named in the bar.
private struct MonthDayPage: View {
    let day: Date
    let loader: MonthLoad
    let retry: () async -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        ThemeList { MonthDay(day: day, loader: loader, named: false, retry: retry) }
            .contentMargins(.top, theme == .plakat ? 28 : 8, for: .scrollContent)  // level with the calendar, under Plakát's field
            .fullTitle(MonthDay.name(day))
            .environment(\.posterTop, PosterTop())
    }
}

private struct DayCell: View {
    let date: Date
    let lessons: [Lesson]
    let hasTest: Bool
    let selected: Bool
    let today: Bool
    /// The break it's in: its band runs behind the days instead of a dot on each.
    let schoolBreak: SchoolBreak?
    /// Its week is still loading: a grey dot on a school day until it's known.
    let awaited: Bool
    let loaded: Bool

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
                // the picked day is filled, today only outlined unless it's the picked one
                .background { if selected { Circle().fill(Color.accent) } else if today { Circle().strokeBorder(Color.accent, lineWidth: 1.5) } }
                .foregroundStyle(selected ? Color(.systemBackground) : today || !real.isEmpty || schoolBreak != nil ? .primary : .secondary)
                .frame(maxWidth: .infinity)
                .background { if let b = schoolBreak { band(b) } }
            HStack(spacing: 3) {
                if !real.isEmpty { Dot(color: .accent) }
                else if awaited && !Calendar.hu.isDateInWeekend(date) { Dot(color: Color(.systemGray3)).skeleton() }
                if hasTest { Dot(color: .red) }
                if changed { Dot(color: .orange) }
                if !events.isEmpty { Dot(color: .purple) }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["\(date.hu("MMMMd"))", today ? "ma" : nil, TimetableNav.spokenLessons(real.count, loaded: loaded, awaited: awaited), hasTest ? "számonkérés" : nil, changed ? "változás" : nil, schoolBreak?.title]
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
    private let items: [(Color, String)] = [(.accent, "Óra"), (.red, "Számonkérés"), (.orange, "Változás"), (.purple, "Esemény")]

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
        .foregroundStyle(.second)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // two by two at most, not a screen of its own
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("monthLegend")
    }
}

/// A free day, week or weekend: a small accent symbol, what it is, and what the loaded timetable says.
private struct FreeTime: View {
    let symbol: String
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title).foregroundStyle(Color.accent).padding(.bottom, 4).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.second) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("timetableFree")
    }
}

/// A day in the week strip: the picked one stands out, today and a day with a test are marked.
private struct DayButton: View {
    let date: Date
    let selected: Bool
    let today: Bool
    let hasTest: Bool
    var load: [DayContent.Block]?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DaySlot(content: DayContent(letter: date.dayLetter, number: date.hu("d"), name: date.hu("EEEE").capitalizedFirst, selected: selected, today: today, hasTest: hasTest, load: load))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.hu("MMMMd EEEE"))\(today ? ", ma" : "")\(hasTest ? ", számonkérés" : "")")
        .accessibilityValue(load.map { $0.isEmpty ? "" : "\(DayContent.count($0)) óra" } ?? "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day")
    }
}
