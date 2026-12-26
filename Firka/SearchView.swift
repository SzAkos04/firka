import SwiftUI

/// Home's search, pushed from its navigation bar. Results lead to the pages that already exist;
/// a teacher narrows the search to them. Nothing is stored, sent or downloaded.
struct SearchView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var active = true
    /// nil until the first one is ready: nothing is "not found" before that.
    @State private var index: [SearchItem]?
    @State private var expanded: Set<SearchItem.Kind> = []
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    /// Counts the moments the time-bound words change (a lesson start or end, midnight, the app back in front).
    @State private var epoch = 0

    /// What the results are made of: the index is rebuilt when one of these changes (an account, a sync, a reveal, a
    /// rename, a hidden lesson, a changed or downloaded week, a message, the time), not on every keystroke or redraw.
    static func signature(_ store: AppStore, epoch: Int) -> Int {
        var h = Hasher()
        h.combine(epoch)
        h.combine(store.accountGeneration)
        h.combine(store.data.updated)
        h.combine(store.data.generation)  // two syncs within one second
        h.combine(store.visibleGrades.map(\.id))
        h.combine(store.timetableRevision)  // a week replaced by one of the same size too
        h.combine(HiddenLessons.shared.rules)
        h.combine(Renames.shared.subjects)
        h.combine(Renames.shared.teachers)
        h.combine(store.data.messageList.map(\.id))
        h.combine(store.data.messageBodies?.count)
        return h.finalize()
    }
    private var signature: Int { Self.signature(store, epoch: epoch) }

    /// The results come from an earlier download: when, so they aren't taken as current.
    private var cachedNote: String? {
        let d = store.data
        guard let u = d.updated, store.error != nil || !d.failed.isEmpty || u < Date().startOfDay else { return nil }
        return "Mentett adatokból · frissítve: \(u.hu("MMMd HH:mm"))"
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let groups = SearchLogic.search(q, in: index ?? [], now: Date())
        ThemeList {
            if let note = cachedNote {
                Label(note, systemImage: "clock.arrow.circlepath").font(.footnote).foregroundStyle(.second)
                    .accessibilityIdentifier("searchCached")
            }
            if q.isEmpty {
                Text("Tantárgyra, tanárra, teremre, órára, jegyre, számonkérésre, házi feladatra, hiányzásra vagy üzenetre kereshetsz.")
                    .foregroundStyle(.second)
            } else if groups.isEmpty, index != nil {
                Section {  // its own: a clear row under the note would square the note's card
                    ContentUnavailableView("Nincs találat", systemImage: "magnifyingglass", description: Text("„\(q)” – próbáld más szóval."))
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("searchEmpty")
                }
            }
            ForEach(groups, id: \.kind) { g in
                let all = expanded.contains(g.kind), shown = all ? g.items : Array(g.items.prefix(3))
                Section {
                    ForEach(shown) { row($0) }
                } header: {
                    HStack {
                        SectionTitle(g.kind.title)
                        Spacer()
                        if g.items.count > 3 {
                            Button(all ? "Kevesebb" : "Mind (\(g.items.count))") { expanded.formSymmetricDifference([g.kind]) }
                                .font(.subheadline).textCase(nil).accentAction()
                                .accessibilityIdentifier("searchMore")
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)  // the keyboard covers half of the results; the default leaves it there
        .navigationTitle("Keresés")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardOverList()
        .searchable(text: $query, isPresented: $active, placement: .navigationBarDrawer(displayMode: .always), prompt: "Keresés a Firkában")
        .task(id: signature) {
            await SearchLogic.prepare(store.data)
            guard !Task.isCancelled else { return }  // something changed meanwhile: the next one's
            let now = Date(), lessons = store.knownLessons
            index = SearchLogic.index(store.data, visibleGrades: store.visibleGrades, lessons: lessons, verified: store.trustedWeeks(at: now),
                                      isHidden: HiddenLessons.shared.isHidden, now: now)
            // once more when its time-bound words change: no polling, a new signature cancels the wait
            try? await Task.sleep(for: .seconds(max(1, SearchLogic.nextChange(lessons, after: now).timeIntervalSinceNow)))
            if !Task.isCancelled { epoch += 1 }
        }
        .onChange(of: phase) { _, p in if p == .active { epoch += 1 } }
        .onChange(of: q) { expanded = [] }
    }

    @ViewBuilder private func row(_ item: SearchItem) -> some View {
        // at the largest sizes the badge goes above, so a long name keeps its whole words
        let layout = AnyLayout.beside(typeSize)
        let label = layout {
            switch item.target {
            case .subject: AverageBadge(value: item.average, size: 34)
            case .grade(let g): GradeBadge(text: g.display, grade: g.level, size: 34)
            default: EmptyView()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.subheadline).foregroundStyle(.second).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // from the name, not the badge's number
        }
        .accessibilityElement(children: .combine)
        Group {
            switch item.target {
            case .subject(let s): NavigationLink(value: s) { label }
            case .lesson(let l): NavigationLink(value: l) { label }
            case .test(let t): NavigationLink(value: t) { label }
            case .homework(let h): NavigationLink(value: h) { label }
            case .grade(let g): NavigationLink(value: g) { label }
            case .message(let m): NavigationLink(value: m) { label }
            case .absence(let a): NavigationLink(value: a) { label }
            case .query(let q): Button { query = q } label: { label }.foregroundStyle(.primary)
            }
        }
        .accessibilityIdentifier("searchResult")
    }
}
