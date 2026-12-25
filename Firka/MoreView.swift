import SwiftUI

struct MoreView: View {
    enum Page: Hashable { case homework, tests, messages, settings, rename, hidden, personalization }
    @Environment(AppStore.self) private var store
    @Binding var path: NavigationPath

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading) {
                        if !store.data.studentName.isEmpty { Text(store.data.studentName).font(.headline) }  // Neptun's isn't known
                        if let s = store.data.schoolName { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Section {
                    if !store.data.university {  // Neptun has no homework or announced tests
                        NavigationLink(value: Page.homework) { Label("Házi feladatok", systemImage: "house") }
                        NavigationLink(value: Page.tests) { Label("Számonkérések", systemImage: "exclamationmark.bubble") }
                    }
                    // the unread count before the chevron, like Mail's mailboxes (.badge would draw it after)
                    let unread = store.data.unreadCount, title = MessageFilter.menuTitle(university: store.data.university)
                    NavigationLink(value: Page.messages) {
                        LabeledContent {
                            if unread > 0 { Text(unread, format: .number) }
                        } label: {
                            Label(title, systemImage: "envelope")
                        }
                    }
                    .accessibilityLabel(title)  // the number once, in words: "3 olvasatlan üzenet"
                    .accessibilityValue(MessageFilter.unreadLabel(unread) ?? "")
                    .accessibilityIdentifier("messagesMenu")
                }
                Section {
                    NavigationLink(value: Page.rename) { Label("Tantárgyak, tanárok átnevezése", systemImage: "pencil") }
                    NavigationLink(value: Page.hidden) { Label("Elrejtett órák", systemImage: "eye.slash") }
                    NavigationLink(value: Page.settings) { Label("Beállítások", systemImage: "gear") }
                }
            }
            .navigationTitle("Egyebek")
            .navigationDestination(for: Page.self) { $0.screen }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
        }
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
        let (open, done, past) = HomeLogic.homeworkSections(store.data.homework, today: today, isDone: OwnMarks.shared.isDone)
        let rows = { (items: [Homework]) in ForEach(items) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } }
        List {
            StaleRow(note: store.staleNote("homework", isEmpty: store.data.homework.isEmpty))
            if !open.isEmpty { Section("Közelgő") { rows(open) } }
            if !done.isEmpty { Section { DisclosureGroup { rows(done) } label: { Text("Kész").accessibilityIdentifier("doneHomework") } } }
            if !past.isEmpty { Section("Korábbi") { rows(past) } }
        }
        .listState("homework", isEmpty: store.data.homework.isEmpty, empty: "Nincs házi feladat", image: "party.popper")
        .navigationTitle("Házi feladatok")
        .refreshable { await store.refresh() }
    }
}

struct TestsList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        // Home's rule: over when its certain lesson has ended, else at the end of its day
        let now = HomeLogic.now(Date())
        let (upcoming, past) = HomeLogic.testSections(store.data.tests, lessons: store.data.lessons, verified: store.trustedWeeks(at: now), now: now)
        List {
            StaleRow(note: store.staleNote("tests", isEmpty: store.data.tests.isEmpty))
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
        }
        .listState("tests", isEmpty: store.data.tests.isEmpty, empty: "Nincs bejelentett számonkérés", image: "checkmark")
        .navigationTitle("Számonkérések")
        .refreshable { await store.refresh() }
    }
}
