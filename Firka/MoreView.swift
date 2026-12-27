import SwiftUI

struct MoreView: View {
    enum Page: Hashable { case homework, tests, messages, settings, rename, hidden, personalization }
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Binding var path: NavigationPath

    var body: some View {
        NavigationStack(path: $path) {
            // its groups have no titles: without cards only the room between them tells them apart
            ThemeList(spacing: theme.style.bare ? .custom(34) : nil) {
                AccountsSection()
                Section {
                    if !store.data.university {  // Neptun has no homework or announced tests
                        NavigationLink(value: Page.homework) { RowLabel("Házi feladatok", systemImage: "house") }
                        NavigationLink(value: Page.tests) { RowLabel("Számonkérések", systemImage: "exclamationmark.bubble") }
                    }
                    // the unread count before the chevron, like Mail's mailboxes (.badge would draw it after)
                    let unread = store.data.unreadCount, title = MessageFilter.menuTitle(university: store.data.university)
                    NavigationLink(value: Page.messages) {
                        LabeledContent {
                            if unread > 0 { Text(unread, format: .number) }
                        } label: {
                            RowLabel(title, systemImage: "envelope")
                        }
                    }
                    .accessibilityLabel(title)  // the number once, in words: "3 olvasatlan üzenet"
                    .accessibilityValue(MessageFilter.unreadLabel(unread) ?? "")
                    .accessibilityIdentifier("messagesMenu")
                }
                Section {
                    NavigationLink(value: Page.rename) { RowLabel("Tantárgyak, tanárok átnevezése", systemImage: "pencil") }
                    NavigationLink(value: Page.hidden) { RowLabel("Elrejtett órák", systemImage: "eye.slash") }
                    NavigationLink(value: Page.settings) { RowLabel("Beállítások", systemImage: "gear") }
                }
            }
            .navigationTitle("Egyebek")
            .navigationDestination(for: Page.self) { $0.screen }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
        }
        .environment(\.posterTop, PosterTop(color: Plakat.more))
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
        let today = HomeLogic.now(Date()).startOfDay
        let (open, done, past) = HomeLogic.homeworkSections(store.shown.homework, today: today, isDone: OwnMarks.shared.isDone)
        let rows = { (items: [Homework]) in ForEach(items) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } }
        ThemeList {
            StaleRow(note: store.staleNote("homework", isEmpty: store.shown.homework.isEmpty))
            if !open.isEmpty { Section("Közelgő") { rows(open) } }
            if !done.isEmpty { Section { DisclosureGroup { rows(done) } label: { Text("Kész").accessibilityIdentifier("doneHomework") } } }
            if !past.isEmpty { Section("Korábbi") { rows(past) } }
        }
        .skeleton(store.firstSync)
        .listState("homework", isEmpty: store.shown.homework.isEmpty, empty: "Nincs házi feladat", image: "party.popper")
        .navigationTitle("Házi feladatok")
        .refreshable { await store.pulled() }
    }
}

struct TestsList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        // Home's rule: over when its certain lesson has ended, else at the end of its day
        let now = HomeLogic.now(Date())
        let (upcoming, past) = HomeLogic.testSections(store.shown.tests, lessons: store.shown.lessons, verified: store.trustedWeeks(at: now), now: now)
        ThemeList {
            StaleRow(note: store.staleNote("tests", isEmpty: store.shown.tests.isEmpty))
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
        }
        .skeleton(store.firstSync)
        .listState("tests", isEmpty: store.shown.tests.isEmpty, empty: "Nincs bejelentett számonkérés", image: "checkmark")
        .navigationTitle("Számonkérések")
        .refreshable { await store.pulled() }
    }
}
