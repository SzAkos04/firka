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
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .homework: HomeworkList()
                case .tests: TestsList()
                case .messages: MessagesList()
                case .settings: SettingsView()
                case .rename: RenameView()
                case .hidden: HiddenLessonsView()
                case .personalization: PersonalizationView()
                }
            }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0) }
        }
    }
}

struct HomeworkList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let today = Date().startOfDay
        let (upcoming, past) = HomeLogic.split(store.data.homework, today: today, date: \.due)
        List {
            StaleRow(note: store.staleNote("homework", isEmpty: store.data.homework.isEmpty))
            if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } } }
            if !past.isEmpty { Section("Korábbi") { ForEach(past) { h in NavigationLink(value: h) { HomeworkRow(hw: h) } } } }
        }
        .listState("homework", isEmpty: store.data.homework.isEmpty, empty: "Nincs házi feladat", image: "party.popper")
        .navigationTitle("Házi feladatok")
        .refreshable { await store.refresh() }
    }
}

struct TestsList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        // #156 Home's rule: over when its certain lesson has ended, else at the end of its day
        let (upcoming, past) = HomeLogic.testSections(store.data.tests, lessons: store.data.lessons, verified: store.trustedWeeks(at: Date()), now: Date())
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

/// The first row of a list that shows what an earlier sync downloaded (#257): a row, not a bar over the list, which
/// smeared the page's large title (AUD-006).
struct StaleRow: View {
    let note: String?
    var id = "listStale"

    var body: some View {
        if let note {
            Label(note, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.pending).accessibilityIdentifier(id)
        }
    }
}

extension AppStore {
    func listStatus(_ kind: String) -> ListState.Status { ListState.status(kind, data: data, loading: loading, syncFailed: syncFailed) }

    /// What `StaleRow` says over a list's cached rows; nil when they are the last sync's, or there are none.
    func staleNote(_ kind: String, isEmpty: Bool, what: String = "adatok") -> String? {
        ListState.staleNote(failed: listStatus(kind) == .failed, isEmpty: isEmpty, what: what)
    }
    var gradesNote: String? { staleNote("grades", isEmpty: data.grades.isEmpty, what: "jegyek") }
}

/// A list's empty state, or, after a failed download, an error instead of "Nincs…".
private struct ListStateModifier: ViewModifier {
    @Environment(AppStore.self) private var store
    let kind: String, isEmpty: Bool, empty: String, image: String

    func body(content: Content) -> some View {
        let status = store.listStatus(kind)
        let failed = status == .failed
        content
            .overlay {
                if isEmpty && status == .loading { ProgressView() }
                else if isEmpty {
                    ContentUnavailableView {
                        Label(ListState.emptyTitle(empty, failed: failed), systemImage: failed ? "exclamationmark.icloud" : image)
                    } actions: {
                        if failed {
                            Button("Újrapróbálás") { Task { await store.refresh() } }
                                .buttonStyle(.bordered).disabled(store.loading).accessibilityIdentifier("listRetry")
                        }
                    }
                }
            }
    }
}

extension View {
    func listState(_ kind: String, isEmpty: Bool, empty: String, image: String) -> some View {
        modifier(ListStateModifier(kind: kind, isEmpty: isEmpty, empty: empty, image: image))
    }
}
