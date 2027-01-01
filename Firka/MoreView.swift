import SwiftUI

struct MoreView: View {
    enum Page: Hashable { case homework, tests, messages, settings, rename, hidden, personalization }
    @Environment(AppStore.self) private var store
    @Binding var path: NavigationPath

    var body: some View {
        HalvesView(path: $path, staying: true) { _ in
            ThemeList {
                AccountsSection()
                Section {
                    if !store.data.university {  // Neptun has no homework or announced tests
                        NavigationLink(value: Page.homework) { RowLabel("Házi feladatok", systemImage: "house") }.opens(Page.homework)
                        NavigationLink(value: Page.tests) { RowLabel("Számonkérések", systemImage: "exclamationmark.bubble") }.opens(Page.tests)
                    }
                    // the unread count before the chevron, like Mail's mailboxes (.badge would draw it after)
                    let unread = store.data.unreadCount, title = MessageFilter.menuTitle(university: store.data.university)
                    NavigationLink(value: Page.messages) {
                        // not LabeledContent: in a narrow row it put the count under the icon
                        HStack {
                            RowLabel(title, systemImage: "envelope")
                            Spacer(minLength: 8)
                            if unread > 0 { Text(unread, format: .number).foregroundStyle(.second).fixedSize() }
                        }
                    }
                    .accessibilityLabel(title)  // the number once, in words: "3 olvasatlan üzenet"
                    .accessibilityValue(MessageFilter.unreadLabel(unread) ?? "")
                    .accessibilityIdentifier("messagesMenu")
                } header: { GroupGap() }
                Section {
                    NavigationLink(value: Page.rename) { RowLabel("Tantárgyak, tanárok átnevezése", systemImage: "pencil") }.opens(Page.rename)
                    NavigationLink(value: Page.hidden) { RowLabel("Elrejtett órák", systemImage: "eye.slash") }.opens(Page.hidden)
                    NavigationLink(value: Page.settings) { RowLabel("Beállítások", systemImage: "gear") }.opens(Page.settings)
                } header: { GroupGap() }
            }
            .navigationTitle("Egyebek")
        } other: { NothingPicked() }
    }
}

extension MoreView.Page {
    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .homework: HomeworkList()
        case .tests: TestsList()
        case .messages: MessagesList()
        case .settings: SettingsView()
        case .rename: RenameView()
        case .hidden: HiddenLessonsView()
        case .personalization: PersonalizationView()
        }
    }
}

struct HomeworkList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        // redrawn as Home is: "Holnap" becomes "Ma" at midnight
        TimelineView(.periodic(from: .now, by: HomeLogic.redraw)) { list(now: HomeLogic.now($0.date)) }
            .skeleton(store.firstSync)
            .listState("homework", isEmpty: store.shown.homework.isEmpty, empty: "Nincs házi feladat", image: "party.popper")
            .navigationTitle("Házi feladatok")
            .refreshable { await store.pulled() }
    }

    private func list(now: Date) -> some View {
        let today = now.startOfDay
        let (open, done, past) = HomeLogic.homeworkSections(store.shown.homework, today: today, isDone: OwnMarks.shared.isDone)
        let rows = { (items: [Homework]) in ForEach(items) { h in NavigationLink(value: h) { HomeworkRow(hw: h, now: now) }.opens(h) } }
        return ThemeList {
            StaleRow(note: store.staleNote("homework", isEmpty: store.shown.homework.isEmpty))
            if !open.isEmpty { Section("Közelgő") { rows(open) } }
            if !done.isEmpty { Section { DisclosureGroup { rows(done) } label: { Text("Kész").accessibilityIdentifier("doneHomework") } } header: { GroupGap() } }
            if !past.isEmpty { Section("Korábbi") { rows(past) } }
        }
    }
}

struct TestsList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: HomeLogic.redraw)) { list(now: HomeLogic.now($0.date)) }
            .skeleton(store.firstSync)
            .listState("tests", isEmpty: store.shown.tests.isEmpty, empty: "Nincs bejelentett számonkérés", image: "checkmark")
            .navigationTitle("Számonkérések")
            .refreshable { await store.pulled() }
    }

    private func list(now: Date) -> some View {
        // Home's rule: over when its certain lesson has ended, else at the end of its day
        let (upcoming, past) = HomeLogic.testSections(store.shown.tests, lessons: store.shown.lessons, verified: store.trustedWeeks(at: now), now: now)
        return ThemeList {
            StaleRow(note: store.staleNote("tests", isEmpty: store.shown.tests.isEmpty))
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { t in NavigationLink(value: t) { TestRow(test: t, now: now) }.opens(t) } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { t in NavigationLink(value: t) { TestRow(test: t, now: now) }.opens(t) } } }
        }
    }
}
