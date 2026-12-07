import SwiftUI

struct MoreView: View {
    enum Page: Hashable { case homework, tests, grades, messages, settings, rename, hidden }
    @Environment(AppStore.self) private var store
    @Binding var path: NavigationPath

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading) {
                        Text(store.data.studentName).font(.headline)
                        if let s = store.data.schoolName { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Section {
                    if !store.data.university {  // Neptun has no homework or announced tests
                        NavigationLink(value: Page.homework) { Label("Házi feladatok", systemImage: "house") }
                        NavigationLink(value: Page.tests) { Label("Számonkérések", systemImage: "exclamationmark.bubble") }
                    }
                    // how many are unread before opening it, as Mail's mailboxes: before the chevron, none at zero
                    // (the list's .badge draws it after the chevron)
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
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .homework: HomeworkList()
                case .tests: TestsList()
                case .grades: AllGradesList()
                case .messages: MessagesList()
                case .settings: SettingsView()
                case .rename: RenameView()
                case .hidden: HiddenLessonsView()
                }
            }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
        }
    }
}

/// Every grade, newest first: Home's "Összes jegy".
struct AllGradesList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        List(GradesLogic.newestFirst(store.visibleGrades)) { g in
            NavigationLink(value: g) { GradeRow(grade: g) }.accessibilityIdentifier("allGradesRow")
        }
        .navigationTitle("Összes jegy")
    }
}

struct HomeworkList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let today = Date().startOfDay
        let (upcoming, past) = HomeLogic.split(store.data.homework, today: today, date: \.due)
        List {
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } } }
        }
        .overlay { if store.data.homework.isEmpty { ContentUnavailableView("Nincs házi feladat", systemImage: "party.popper") } }
        .navigationTitle("Házi feladatok")
        .refreshable { await store.refresh() }
    }
}

struct TestsList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let today = Date().startOfDay
        let (upcoming, past) = HomeLogic.split(store.data.tests, today: today, date: \.date)
        List {
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { t in NavigationLink(value: t) { TestRow(test: t) } } } }
        }
        .overlay { if store.data.tests.isEmpty { ContentUnavailableView("Nincs bejelentett számonkérés", systemImage: "checkmark") } }
        .navigationTitle("Számonkérések")
        .refreshable { await store.refresh() }
    }
}
