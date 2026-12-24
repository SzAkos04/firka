import SwiftUI

// The screens that differ for a university (Neptun): grades by credits and terms, exams instead of absences.

struct UniversityGradesView: View {
    @Environment(AppStore.self) private var store
    @State private var semester: String?
    /// Other terms' downloads, by term.
    @State private var loads = TermLoads()

    var body: some View {
        let data = store.data
        let current = data.semesters.first { $0.current } ?? data.semesters.first
        let picked = semester.flatMap { id in data.semesters.first { $0.id == id } } ?? current
        let shown = picked == current
            ? TermScreen.current(data, loading: store.loading, syncFailed: store.syncFailed)
            : loads.screen(picked?.id ?? "")
        let courses = shown.courses
        let avg = CreditAverages(store.forSummary(courses))
        // a course without its credits, or every result still to reveal: no confident numbers from what's left
        let unknown = avg.incomplete || avg.average == nil && courses.contains(where: store.isHidden)

        NavigationStack {
            List {
                if TermState.showsNewGrades(picked: picked?.id, current: current?.id) { NewGradesSection() }
                Section {
                    if !courses.isEmpty || shown.empty != nil {
                        // like the KRÉTA grades screen: the average as a badge, the rest as rows
                        HStack(spacing: 12) {
                            if avg.average == nil, courses.contains(where: store.isHidden) {
                                GradeBadge(text: "?", grade: nil, size: 56, corner: Concentric.header)  // there is one, behind the hidden grades
                            } else {
                                AverageBadge(value: avg.average, size: 56, corner: Concentric.header)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Súlyozott átlag").font(.headline)
                                Text("\(avg.gradedCredits.creditText) kredit alapján").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .headerBadgeRow()
                        LabeledContent("Kreditindex", value: unknown ? "–" : avg.creditIndex.hu2)
                        LabeledContent("Korrigált kreditindex", value: unknown ? "–" : avg.correctedCreditIndex.hu2)
                        LabeledContent("Teljesített kredit", value: unknown ? "–" : "\(avg.completed.creditText) / \(avg.taken.creditText)")
                    }
                } header: {
                    if data.semesters.count > 1, let picked {
                        Picker("Félév", selection: Binding(get: { picked.id }, set: { semester = $0 })) {
                            ForEach(data.semesters) { Text($0.name).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                        .textCase(nil)
                        .accessibilityIdentifier("semesterPicker")
                    } else if let picked {
                        Text(picked.name)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {  // one view: a footer shows only its first (AUD-021)
                        if picked == current, data.courseListUnavailable == true, !courses.isEmpty, shown.problem == nil { Text("A korábban letöltött tárgyak láthatók.") }
                        if avg.unverified { Text("Egy vagy több tárgy eredményét nem sikerült frissíteni, ezért az összesítés a korábban letöltött eredményekkel számol.") }
                        if avg.incomplete { Text("Egy vagy több tárgy kreditszáma hiányzik, ezért az összesítés nem teljes.") }
                        else if courses.contains(where: store.isHidden) { Text("A rejtett jegyek a felfedésük után számítanak bele.") }
                        else if avg.awaiting > 0 { Text("\(avg.awaiting.creditText) kredit eredménye még nincs beírva, ezért az indexek csak a már beírt eredményekkel számolnak.") }
                    }
                }
                Section("Tárgyak") {
                    // in the list, not over it: the term picker stays usable
                    if shown.loading { ProgressView().frame(maxWidth: .infinity) }
                    if let problem = shown.problem {
                        VStack(spacing: 8) {
                            Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("Újrapróbálás") {
                                if picked == current { Task { await store.refresh() } }
                                else if let picked { Task { await loads.load(picked.id) { await store.courses(semester: picked, refresh: true) } } }
                            }
                                .accentAction().accessibilityIdentifier("termRetry")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if let empty = shown.empty { Text(empty).foregroundStyle(.secondary) }
                    ForEach(courses) { CourseRow(course: $0, hidden: store.isHidden($0)) }
                }
            }
            .navigationTitle("Jegyek")
            .refreshable {
                await store.refresh()
                if let picked, picked != current { await loads.load(picked.id) { await store.courses(semester: picked, refresh: true) } }
            }
            .task(id: picked?.id) {
                guard let picked, picked != current, loads.needsLoad(picked.id) else { return }
                await loads.load(picked.id) { await store.courses(semester: picked) }  // kept under its own term
            }
        }
    }
}

/// A term's course and its result.
struct CourseRow: View {
    let course: Grade
    let hidden: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let c = course
        let layout = AnyLayout.beside(typeSize)
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.subject.name)
                Text([c.credit.map { "\($0.creditText) kredit" }, c.mode].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if c.resultUnavailable == true {
                    Text(c.number == nil && c.text == nil ? "Az eredményét nem sikerült letölteni" : "Az eredményét nem sikerült frissíteni")
                        .font(.caption).foregroundStyle(Color.pending)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if c.number != nil, hidden {  // no result yet is no surprise: "–"
                GradeBadge(text: "?", grade: nil)
            } else if c.number == nil, let text = c.text {  // a text result (Aláírva, Megfelelt)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            } else {
                GradeBadge(text: c.number.map(String.init) ?? "–", grade: c.number)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ExamsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let (upcoming, past) = HomeLogic.split(store.data.exams, today: Date().startOfDay, date: \.start)
        NavigationStack {
            List {
                if !upcoming.isEmpty { Section("Közelgő") { ForEach(upcoming) { ExamRow(exam: $0) } } }
                if !past.isEmpty { Section("Korábbi") { ForEach(past) { ExamRow(exam: $0) } } }
            }
            .overlay {
                if store.data.exams.isEmpty {
                    if store.isDemo {
                        ContentUnavailableView(NeptunProvider.examsEmptyText(demo: true), systemImage: "checkmark.seal")
                    } else {
                        ContentUnavailableView(NeptunProvider.examsEmptyText(demo: false), systemImage: "hourglass",
                                               description: Text("A vizsgáidat egyelőre a Neptun saját felületén látod."))
                    }
                }
            }
            .navigationTitle("Vizsgák")
            .refreshable { await store.refresh() }
        }
    }
}

extension AnyLayout {
    /// A row's words with its badge beside them; under them at the largest text, where the words need the width (AUD-008).
    static func beside(_ size: DynamicTypeSize) -> AnyLayout {
        size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
    }
}

struct ExamRow: View {
    let exam: Exam
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // not a button: there is nothing to open yet
        let layout = AnyLayout.beside(typeSize)
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(exam.subject.name)
                Text([exam.start.hu("MMMMd EEEE HH:mm"), exam.room, exam.kind].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let r = exam.result { GradeBadge(text: "\(r)", grade: r) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("examRow")
    }
}
