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

extension Subject {
    /// What one subject's names are gathered by: its id. A university's is the course code ("EA"), which unrelated
    /// subjects share, and a blank one is none: then the name itself.
    func nameKey(university: Bool) -> String { university ? raw : id.meaningful ?? raw }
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
    /// The name last typed into: its row stays, though the new name may not match the search any more.
    @State private var typed: String?

    var body: some View {
        @Bindable var r = Renames.shared
        let (subjects, teachers) = Renames.names(in: store.data)
        ThemeForm {
            Section {
                ForEach(subjects.filter { !filtered($0).isEmpty }, id: \.self) { names in
                    RenameRow(original: names[0], custom: custom(under: names).noting { typed = names[0] }, editing: $editing)
                }
            } header: {
                SectionTitle("Tantárgyak")
            } footer: { Note {
                Text("Az új név mindenhol megjelenik. Üresen hagyva a \(store.data.university ? "Neptunban szereplő" : "KRÉTA-beli") név marad.")
            } }
            if !teachers.isEmpty {
                Section("Tanárok") {
                    ForEach(filtered(teachers), id: \.self) { t in RenameRow(original: t, custom: $r.teachers[t].noting { typed = t }, editing: $editing) }
                }
            }
        }
        .keyboardOverList(editing: editing)
        .searchable(text: $search, prompt: "Keresés")
        .onChange(of: search) { typed = nil }
        .navigationTitle("Átnevezés")
        .onAppear {
            let all = Renames.spread(r.subjects, over: subjects)
            if all != r.subjects { r.subjects = all }
        }
        // the widget and the Live Activity get their lesson names from the saved data
        .onDisappear { store.lessonsChanged() }
    }

    /// One new name for a subject, saved under every name KRÉTA has for it.
    private func custom(under names: [String]) -> Binding<String?> {
        Binding(get: { names.lazy.compactMap { Renames.shared.subjects[$0] }.first },
                set: { new in for name in names { Renames.shared.subjects[name] = new } })
    }

    private func filtered(_ names: [String]) -> [String] {
        Renames.shown(names, search: search, keep: typed) { Renames.shared.subjects[$0] ?? Renames.shared.teachers[$0] }
    }
}

private extension Binding where Value: Sendable {
    /// `note` runs before every write.
    func noting(_ note: @escaping @MainActor () -> Void) -> Binding {
        Binding(get: { wrappedValue }, set: { note(); wrappedValue = $0 })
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
    /// Every subject's names and every teacher in the data, once each, in Hungarian alphabetical order. A subject's names:
    /// all that came under one id (KRÉTA's timetable can call it shorter than its grades), the longest, shown, first.
    static func names(in d: Snapshot) -> (subjects: [[String]], teachers: [String]) {
        let all = d.grades.map(\.subject) + d.lessons.compactMap(\.subject) + d.tests.map(\.subject)
            + d.homework.map(\.subject) + d.absences.map(\.subject)
        var groups: [Set<String>] = []  // no name in two of them
        for same in Dictionary(grouping: all, by: { $0.nameKey(university: d.university) }).values {
            var names = Set(same.map(\.raw.capitalizedFirst))
            groups.removeAll { group in
                if group.isDisjoint(with: names) { return false }
                names.formUnion(group)
                return true
            }
            groups.append(names)
        }
        // not the school system's own notes: "Rendszerüzenet" is nobody to rename
        let notes = d.messageList.filter { $0.source == "f" && $0.author?.localizedCaseInsensitiveContains("rendszer") != true }
        let teachers = Set(d.lessons.flatMap { [$0.teacher, $0.substitute] }
                           + d.grades.map(\.teacher) + d.tests.map(\.teacher) + d.homework.map(\.teacher)
                           + notes.map(\.author)).compactMap { $0 }
        let sort = { (a: [String]) in a.sorted { $0.compare($1, locale: .hu) == .orderedAscending } }
        let before = { (a: String, b: String) in a.compare(b, locale: .hu) == .orderedAscending }
        let subjects = groups.map { $0.sorted { $0.count != $1.count ? $0.count > $1.count : before($0, $1) } }
        return (subjects.sorted { before($0[0], $1[0]) }, sort(teachers))
    }

    /// A subject renamed under one of its names only (the other came later, or two rows listed them): the rest get it too.
    static func spread(_ renames: [String: String], over subjects: [[String]]) -> [String: String] {
        subjects.reduce(into: renames) { renames, names in
            guard let new = names.compactMap({ renames[$0] }).first else { return }
            for name in names where renames[name] == nil { renames[name] = new }
        }
    }

    static func shown(_ names: [String], search: String, keep: String?, custom: (String) -> String?) -> [String] {
        names.filter { $0 == keep || matches($0, search: search, custom: custom($0)) }
    }

    /// The search on the rename screen finds the original and the own name.
    static func matches(_ name: String, search: String, custom: String?) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search) || (custom ?? "").localizedCaseInsensitiveContains(search)
    }
}
