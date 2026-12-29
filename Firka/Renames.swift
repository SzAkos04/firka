import Observation
import SwiftUI

/// The user's own names for subjects and teachers, keyed by the name KRÉTA sends; every screen updates at once.
@Observable
final class Renames {
    // changed from the UI (main thread); the background task only reads it while the UI is away
    nonisolated(unsafe) static let shared = Renames()

    var subjects: [String: String] { didSet { UserDefaults.standard.set(subjects, forKey: Pref.renameSubjects) } }
    var teachers: [String: String] { didSet { UserDefaults.standard.set(teachers, forKey: Pref.renameTeachers) } }

    private init() { (subjects, teachers) = (Self.saved(Pref.renameSubjects), Self.saved(Pref.renameTeachers)) }
    private static func saved(_ key: String) -> [String: String] { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }

    /// Another account's settings are in place (Accounts).
    func reload() {
        let (s, t) = (Self.saved(Pref.renameSubjects), Self.saved(Pref.renameTeachers))
        if s != subjects { subjects = s }
        if t != teachers { teachers = t }
    }

    func subject(_ original: String) -> String { Self.pick(subjects[original], original) }
    func teacher(_ original: String) -> String { Self.pick(teachers[original], original) }

    /// A blank custom name means "use the original".
    static func pick(_ custom: String?, _ original: String) -> String { custom?.meaningful ?? original }
}

extension Subject {
    /// The subject name to show: the user's own, or the school system's with a capital first letter.
    var name: String { Renames.shared.subject(raw.capitalizedFirst) }
}

extension String {
    /// A teacher's name as the user renamed it.
    var renamedTeacher: String { Renames.shared.teacher(self) }
}

/// Egyebek › Tantárgyak, tanárok átnevezése: every subject and teacher from the cached data, with a field for an own name.
struct RenameView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @FocusState private var editing: Bool

    var body: some View {
        @Bindable var r = Renames.shared
        let (subjects, teachers) = Renames.names(in: store.data)
        ThemeForm {
            Section {
                ForEach(filtered(subjects), id: \.self) { s in RenameRow(original: s, custom: $r.subjects[s], editing: $editing) }
            } header: {
                SectionTitle("Tantárgyak")
            } footer: { Note {
                Text("Az új név mindenhol megjelenik. Üresen hagyva a \(store.data.university ? "Neptunban szereplő" : "KRÉTA-beli") név marad.")
            } }
            if !teachers.isEmpty {
                Section("Tanárok") {
                    ForEach(filtered(teachers), id: \.self) { t in RenameRow(original: t, custom: $r.teachers[t], editing: $editing) }
                }
            }
        }
        .keyboardOverList(editing: editing)
        .searchable(text: $search, prompt: "Keresés")
        .navigationTitle("Átnevezés")
        // the widget and the Live Activity get their lesson names from the saved data
        .onDisappear { store.lessonsChanged() }
    }

    private func filtered(_ names: [String]) -> [String] {
        names.filter { Renames.matches($0, search: search, custom: Renames.shared.subjects[$0] ?? Renames.shared.teachers[$0]) }
    }
}

private struct RenameRow: View {
    let original: String
    @Binding var custom: String?
    let editing: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(original).font(.caption).foregroundStyle(.second)
            HStack {
                TextField(original, text: Binding(get: { custom ?? "" }, set: { custom = $0.isEmpty ? nil : $0 }), prompt: Text("Új név").foregroundStyle(.second))
                    .accessibilityLabel(original)  // iOS says the prompt in its place
                    .autocorrectionDisabled()
                    .focused(editing)
                if custom != nil {
                    Button { custom = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Eredeti név visszaállítása")
                }
            }
        }
    }
}

extension Renames {
    /// Every subject and teacher in the data, once each, in Hungarian alphabetical order.
    static func names(in d: Snapshot) -> (subjects: [String], teachers: [String]) {
        let subjects = Set(d.grades.map(\.subject.raw) + d.lessons.compactMap { $0.subject?.raw } + d.tests.map(\.subject.raw)
                           + d.homework.map(\.subject.raw) + d.absences.map(\.subject.raw)).map(\.capitalizedFirst)
        let teachers = Set(d.lessons.flatMap { [$0.teacher, $0.substitute] }
                           + d.grades.map(\.teacher) + d.tests.map(\.teacher) + d.homework.map(\.teacher)
                           + d.messageList.filter { $0.source == "f" }.map(\.author)).compactMap { $0 }
        let sort = { (a: [String]) in a.sorted { $0.compare($1, locale: .hu) == .orderedAscending } }
        return (sort(Array(subjects)), sort(teachers))
    }

    /// The search on the rename screen finds the original and the own name.
    static func matches(_ name: String, search: String, custom: String?) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search) || (custom ?? "").localizedCaseInsensitiveContains(search)
    }
}
