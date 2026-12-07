import SwiftUI

struct TimetableView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    /// A day to open on (a timetable notification's); cleared once shown.
    @Binding var opening: Date?
    @State private var week = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: []).startOfWeek
    @State private var day = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: [])
    @State private var loader = TimetableLoad()
    private var lessons: [Lesson] { loader.lessons }
    private var loading: Bool { loader.loading }
    @AppStorage(Pref.timetableMonth) private var monthMode = false
    @AppStorage(Pref.dayTimeline) private var timeline = false
    @State private var showHidden = false
    @State private var monthLessonDays = Set<Date>()
    @State private var opened = false
    @State private var autoSelected: Date?
    /// Why it opened on another day than today; shown while that day is still the one it picked.
    @State private var entryNote: String?
    @State private var path = NavigationPath()
    @ScaledMetric(relativeTo: .headline) private var titleWidth = 140.0  // fixed, so the arrows don't move from week to week

    /// Days with real lessons: the cached this/next week plus the loaded one.
    private var lessonDays: Set<Date> { TimetableNav.lessonDays(store.data.lessons + lessons).union(monthLessonDays) }
    private var days: [Date] { TimetableNav.days(week: week, lessonDays: lessonDays) }
    /// Today, for "Ma", the strip and the notes (UI tests: FIRKA_TIMETABLE_ENTRY_NOW's day).
    private var today: Date {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_TIMETABLE_ENTRY_NOW"], let d = ISO8601DateFormatter().date(from: s) { return d.startOfDay }
        #endif
        return Date().startOfDay
    }

    private func show(_ d: Date) {
        day = TimetableNav.openingDay(today: d, lessonDays: lessonDays)
        week = day.startOfWeek
    }

    /// The asked day itself, even a Saturday: a lesson on it changed.
    private func openTimetable() {
        if opening != nil { openAsked(); return }
        guard !opened || day == autoSelected else { return }
        var now = Date()
        #if DEBUG
        // UI tests: the clock at the first opening, and (FIRKA_TIMETABLE_RETURN_NOW) at any later one
        let env = ProcessInfo.processInfo.environment
        if let date = (opened ? env["FIRKA_TIMETABLE_RETURN_NOW"] : nil) ?? env["FIRKA_TIMETABLE_ENTRY_NOW"] {
            now = ISO8601DateFormatter().date(from: date) ?? now
        }
        #endif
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
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                // one picked day for both views: the month opens on the week's day, the week on the month's
                if monthMode { MonthTimetable(selected: $day, lessonDays: $monthLessonDays) { path.append($0) } } else { weekView }
            }
            .onChange(of: monthMode) { if !monthMode { show(day) } }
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
                ToolbarItem(placement: .topBarLeading) {
                    // the day as a list or as a time grid; the picked day stays
                    Menu {
                        Picker("A nap", selection: $timeline) {
                            Label("Lista", systemImage: "list.bullet").tag(false)
                            Label("Időrács", systemImage: "calendar.day.timeline.left").tag(true)
                        }
                    } label: {
                        Label("A nap: \(timeline ? "Időrács" : "Lista")", systemImage: timeline ? "calendar.day.timeline.left" : "list.bullet")
                    }
                    .accessibilityIdentifier("dayLayout")
                }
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
            .safeAreaInset(edge: .bottom) { UndoHideBanner() }
        }
    }

    private var weekView: some View {
            VStack(spacing: 0) {
                // arrows by the title, not over the edge days (mis-taps); the fixed width keeps them still
                HStack(spacing: 4) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Előző hét").accessibilityIdentifier("previousWeek")
                    Text("\(week.hu("MMMd")) – \(week.adding(days: 6).hu("MMMd"))").font(.headline)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: titleWidth)
                        .accessibilityIdentifier("weekTitle")
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Következő hét").accessibilityIdentifier("nextWeek")
                }
                .font(.title3.weight(.semibold))
                .padding(.bottom, 4)

                if let note = (day == autoSelected ? entryNote : nil)
                    ?? TimetableNav.weekendNote(today: today, shown: day, lessonDays: lessonDays) {
                    Text(note).font(.footnote).foregroundStyle(.secondary).padding(.bottom, 4).accessibilityIdentifier("entryNote")
                }

                let testDays = Set(store.data.tests.map { $0.date.startOfDay })
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { d in
                        DayButton(date: d, selected: d == day, today: d == today, hasTest: testDays.contains(d)) { day = d }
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
                Button("Ma") { show(TimetableNav.openingDay(today: today, lessonDays: lessonDays)) }
                    .disabled(TimetableNav.isAtToday(day: day, today: today, lessonDays: lessonDays))
            }
            .task(id: week) { await load() }
            .onChange(of: store.data.updated) { Task { await load() } }
    }

    private var dayList: some View {
        let items = lessons.filter { $0.start.startOfDay == day }.sorted { $0.start < $1.start }
        let events = items.filter(\.isEvent)
        let real = items.filter { !$0.isEvent }
        let hidden = real.filter(HiddenLessons.shared.isHidden)
        let shown = showHidden ? real : real.filter { !hidden.contains($0) }
        let tests = HomeLogic.dayTests(store.data.tests, lessons: shown, day: day)
        return List {
            ForEach(events) { e in
                Label(e.name ?? "Esemény", systemImage: "flag.fill").foregroundStyle(.purple)
            }
            if timeline && !shown.isEmpty {
                DayTimeline(lessons: shown, hidden: hidden, tests: tests.inLesson) { path.append($0) }
            } else {
                ForEach(shown) { l in
                    NavigationLink(value: l) {
                        TimelineView(.everyMinute) { ctx in LessonRow(lesson: l, active: l.isOn(at: ctx.date), test: tests.inLesson[l.id]) }
                    }
                        .accessibilityIdentifier("lessonRow")
                        .opacity(hidden.contains(l) ? 0.45 : 1)
                        .hideLessonActions(l)
                }
            }
            HiddenFooter(count: hidden.count, showing: $showHidden)
            if !tests.rest.isEmpty {
                Section("Számonkérés") { ForEach(tests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } } }
            }
        }
        .overlay {
            if loading && items.isEmpty { ProgressView() }
            else if real.isEmpty && events.isEmpty && tests.rest.isEmpty {
                if store.isLoaded(week: week) { ContentUnavailableView("Nincs óra", systemImage: "sun.max") }
                else {
                    ContentUnavailableView {
                        Label("Nem sikerült betölteni", systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                            .buttonStyle(.bordered).accessibilityIdentifier("timetableRetry")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)  // the strip's grey all the way down, also with nothing in the list
        .onChange(of: day) { showHidden = false }
        .refreshable { await store.refresh(); await load() }
    }

    private func move(_ weeks: Int) {
        (week, day) = TimetableNav.move(week: week, by: weeks, today: today, lessonDays: lessonDays)
    }

    /// Swipe to the next/previous school day, crossing weeks.
    private func step(_ dir: Int) {
        (week, day) = TimetableNav.step(day: day, week: week, lessonDays: lessonDays, by: dir)
    }

    private func load() async {
        let asked = week
        // paged to another week meanwhile: its own load sets the list
        await loader.load({ await store.lessons(week: asked) }, stillShown: { asked == week })
    }
}

/// Calendar month: dots for lessons, tests, changes and school-calendar events; the chosen day's lessons below.
struct MonthTimetable: View {
    @Environment(AppStore.self) private var store
    @Binding var selected: Date
    @State private var month: Date

    @Binding var lessonDays: Set<Date>
    /// Opens a lesson from the time grid.
    let open: (Lesson) -> Void

    init(selected: Binding<Date>, lessonDays: Binding<Set<Date>>, open: @escaping (Lesson) -> Void) {
        self.open = open
        _lessonDays = lessonDays
        _selected = selected
        _month = State(initialValue: selected.wrappedValue.startOfMonth)
    }
    @State private var loader = MonthLoad()
    @AppStorage(Pref.dayTimeline) private var timeline = false
    private var lessons: [Lesson] { loader.lessons }
    private var loading: Bool { loader.loading }
    @State private var showHidden = false

    private var days: [Date] { TimetableNav.monthDays(month) }
    private var leadingBlanks: Int { TimetableNav.leadingBlanks(month: month) }

    var body: some View {
        let byDay = Dictionary(grouping: lessons) { $0.start.startOfDay }
        let tests = Dictionary(grouping: store.data.tests) { $0.date.startOfDay }
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        List {
            Section {
                HStack {
                    Button { change(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Előző hónap")
                    Spacer()
                    Text(month.hu("yMMMM").capitalizedFirst).font(.headline)
                    Spacer()
                    Button { change(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Következő hónap")
                }
                .buttonStyle(.borderless)

                HStack(spacing: 0) {
                    ForEach(Array(["H", "K", "Sz", "Cs", "P", "Sz", "V"].enumerated()), id: \.offset) { _, d in
                        Text(d).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                LazyVGrid(columns: cols, spacing: 6) {
                    // ids must not clash with the day cells' ids (dates), so blanks get negative numbers
                    ForEach(0..<leadingBlanks, id: \.self) { i in Color.clear.frame(height: 44).id(-1 - i) }
                    ForEach(days, id: \.self) { d in
                        DayCell(date: d, lessons: byDay[d] ?? [], hasTest: tests[d] != nil,
                                selected: d == selected, today: d == Date().startOfDay)
                            .onTapGesture { selected = d }
                    }
                }
                .overlay(alignment: .topTrailing) { if loading { ProgressView().controlSize(.small) } }
                .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                    change(v.translation.width < 0 ? 1 : -1)
                })
            }

            Section(selected.hu("MMMMd EEEE").capitalizedFirst) {
                let items = (byDay[selected] ?? []).sorted { $0.start < $1.start }
                ForEach(items.filter(\.isEvent)) { e in
                    Label(e.name ?? "Esemény", systemImage: "flag.fill").foregroundStyle(.purple)
                }
                let real = items.filter { !$0.isEvent }
                let hidden = real.filter(HiddenLessons.shared.isHidden)
                let shown = showHidden ? real : real.filter { !hidden.contains($0) }
                let dayTests = HomeLogic.dayTests(tests[selected] ?? [], lessons: shown, day: selected)
                if timeline && !shown.isEmpty {
                    DayTimeline(lessons: shown, hidden: hidden, tests: dayTests.inLesson, open: open)
                } else {
                    ForEach(shown) { l in
                        NavigationLink(value: l) { LessonRow(lesson: l, test: dayTests.inLesson[l.id]) }
                            .opacity(hidden.contains(l) ? 0.45 : 1)
                            .hideLessonActions(l)
                    }
                }
                HiddenFooter(count: hidden.count, showing: $showHidden)
                ForEach(dayTests.rest) { t in NavigationLink(value: t) { TestRow(test: t) } }
                if items.isEmpty && tests[selected] == nil {
                    // the selected day's own week: another week still loading doesn't hold it
                    let weekLoading = loader.isLoading(week: selected.startOfWeek)
                    let failed = !weekLoading && !store.isLoaded(week: selected.startOfWeek)
                    HStack {
                        Text(weekLoading ? "Betöltés…" : failed ? "Nem sikerült betölteni" : "Nincs óra").foregroundStyle(.secondary)
                        if failed {
                            Spacer()
                            Button("Újrapróbálás") { Task { await store.refresh(); await load() } }
                                .accessibilityIdentifier("timetableRetry")
                        }
                    }
                }
            }

            Section {
                HStack(spacing: 14) {
                    Legend(color: .accentColor, text: "óra")
                    Legend(color: .red, text: "dolgozat")
                    Legend(color: .orange, text: "változás")
                    Legend(color: .purple, text: "esemény")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
            }
        }
        .toolbar {
            // where the week view's "Ma" leads too: on a free weekend, the next school day
            let opening = TimetableNav.openingDay(today: Date().startOfDay, lessonDays: TimetableNav.lessonDays(store.data.lessons + lessons))
            Button("Ma") { month = opening.startOfMonth; selected = opening }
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
        selected = month == Date().startOfMonth ? Date().startOfDay : month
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

    var body: some View {
        let real = lessons.filter { !$0.isEvent && !HiddenLessons.shared.isHidden($0) }
        let changed = real.contains { $0.cancelled || $0.substitute != nil }
        let event = lessons.contains { $0.isEvent }
        VStack(spacing: 3) {
            Text(date.hu("d"))
                .font(.callout.monospacedDigit().weight(today ? .bold : .regular))
                .frame(width: 32, height: 32)
                // today in the accent colour, no tinted circle (it failed the contrast audit)
                .background(selected ? Color.accentColor : .clear, in: Circle())
                .foregroundStyle(selected ? Color(.systemBackground) : today ? Color.accentColor : real.isEmpty ? .secondary : .primary)
            HStack(spacing: 3) {
                if !real.isEmpty { Dot(color: .accentColor) }
                if hasTest { Dot(color: .red) }
                if changed { Dot(color: .orange) }
                if event { Dot(color: .purple) }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(date.hu("MMMMd")), \(real.count) óra\(hasTest ? ", dolgozat" : "")\(changed ? ", változás" : "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("monthDay")
    }
}

private struct Dot: View {
    let color: Color
    var body: some View { Circle().fill(color).frame(width: 5, height: 5) }
}

private struct Legend: View {
    let color: Color
    let text: String
    var body: some View { HStack(spacing: 4) { Dot(color: color); Text(text) } }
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
                Text(date.hu("EEEEE"))  // H, K, Sz…
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(date.hu("d"))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(selected ? Color(.systemBackground) : today ? Color.accentColor : .primary)  // white would vanish on the dark-mode lime circle
                    .frame(width: 36, height: 36)
                    .background {
                        if selected { Circle().fill(today ? Color.accentColor : .primary) }
                        else if today { Circle().fill(Color.accentColor.opacity(0.18)) }
                    }
                Circle()
                    .fill(hasTest ? Color.red : .clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.hu("MMMMd EEEE"))\(today ? ", ma" : "")\(hasTest ? ", dolgozat" : "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day")
    }
}
