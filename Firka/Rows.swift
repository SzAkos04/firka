import SwiftUI

// MARK: - Rows used on several screens

struct LessonRow: View {
    let lesson: Lesson
    var active = false
    /// The test announced for it, shown as a line of its own.
    var test: AnnouncedTest?
    /// The lesson is over, so is its test; no mark for it.
    var over = false
    /// Hidden by the student, shown by "Mutasd".
    var hidden = false
    /// Órarend: its time to scale.
    var rail: LessonContent.Rail?

    var body: some View {
        // a test is linked but not loaded (and not over): a mark of its own
        let bareTestMark: Bool = test == nil && lesson.testID != nil && !over
        LessonRowSlot(content: LessonContent(
            number: lesson.number, name: lesson.title, details: lesson.rowDetails, start: lesson.start.time, end: lesson.end.time, test: test?.line,
            marks: [bareTestMark ? .init(id: "exclamationmark.bubble.fill", color: .red) : nil, lesson.homeworkID != nil ? .init(id: "house.fill", color: .blue) : nil].compactMap { $0 },
            active: active, over: over, rail: rail, cancelled: lesson.cancelled, substituted: lesson.substitute != nil))
        .accessibilityElement(children: .combine)
        // subject, state, time, room, then the test shown in the row; the icons as their own words
        .accessibilityLabel(lesson.spokenRow(hidden: hidden, test: test))
        .accessibilityValue(lesson.spokenMarks(test: bareTestMark))
    }
}

extension Grade {
    /// Under the subject in a grade's row.
    var rowDetails: String {
        // a term grade's kind stands under its day already
        [level == nil ? text : nil, topic ?? mode ?? (isMidYear ? kindText : nil)].compactMap { $0 }.joined(separator: " · ")
    }
}

struct GradeRow: View {
    let grade: Grade
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // text grades ("Nem írt" etc.) only have a short "-" badge, so spell them out here
        let details = grade.rowDetails
        let badge = GradeBadge(text: grade.badge, grade: grade.level)
        let when = Group {
            Text(grade.date.hu("MMMd").unbroken)
            if let w = grade.weightNote(beside: details) { Text(w) }
            if !grade.isMidYear { Text(grade.kindText ?? "") }
        }
        .font(.caption)
        .foregroundStyle(.second)
        if typeSize.isAccessibilitySize {
            // beside each other the name would break into pieces: it gets the row's width, the day goes by the badge
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    badge
                    VStack(alignment: .leading, spacing: 0) { when }.accessibilitySortPriority(-1)  // said last, as at ordinary sizes
                }
                Text(grade.subject.name).font(.body)  // wide enough for iOS to hyphenate a long word properly
                if !details.isEmpty { Text(details).font(.caption).foregroundStyle(.second) }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        } else {
            HStack(spacing: 12) {
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(grade.subject.name).rowName()
                    if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(.second).lineLimit(1) }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // from the name, as in a lesson's row
                Spacer()
                VStack(alignment: .trailing, spacing: 2) { when }
            }
        }
    }
}

/// On Home and in the list alike: the subject, what it is, and when: "Holnap, 2. óra · 8:55–9:40"
/// only when its lesson is certain (`HomeLogic.testWhen`), else the day.
struct TestRow: View {
    let test: AnnouncedTest
    /// The parent's clock: a row reading the time itself isn't redrawn when only the day changes.
    let now: Date
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        let when = HomeLogic.testWhen(test, lessons: store.knownLessons, verified: store.trustedWeeks(at: now), now: now)
        VStack(alignment: .leading, spacing: 2) {
            Text(test.subject.name).fontWeight(theme.style.lead)
            Text(test.line).font(.caption).foregroundStyle(.second)
            Text(when).font(.caption).foregroundStyle(when.hasSuffix(Lesson.testCancelled) ? Color.cancelled : .primary)
                .accessibilityIdentifier("testWhen")
        }
    }
}

struct HomeworkRow: View {
    let hw: Homework
    /// The parent's clock, as `TestRow`'s.
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    var body: some View {
        // the day beside the subject; under it at the largest text, so a long name keeps its width
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(hw.subject.name).fontWeight(theme.style.lead)
                Text((hw.html ?? "").strippingTags).font(.caption).foregroundStyle(.second).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let state = OwnMarks.shared.homeworkState(hw) {
                Label(state, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.second)
            } else {
                // relative, by Budapest's days ("Holnap"); the date stays on its page
                let due = HomeLogic.dayText(hw.due, now: now)
                Text(due).font(.caption)
                    .accessibilityLabel("Határidő: \(due.lowercased())")
                    .accessibilityIdentifier("homeworkDue")
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // a Label ("Megoldva") would move it to its own text
        .swipeActions { HomeworkTickButton(hw: hw).tint(Color.accent) }  // VoiceOver's action too
    }
}

/// The student's own tick, on a row's swipe and on the homework's page; none where KRÉTA says "Megoldva".
struct HomeworkTickButton: View {
    let hw: Homework

    var body: some View {
        if hw.done != true {
            let ticked = OwnMarks.shared.isDone(hw)
            Button(ticked ? "Mégsincs kész" : "Kész vagyok vele", systemImage: ticked ? "arrow.uturn.backward" : "checkmark") {
                OwnMarks.shared.toggleHomework(hw.id)
            }
        }
    }
}

extension AnnouncedTest {
    /// Its kind and topic for a lesson's row ("Írásbeli témazáró · Az Árpád-kor").
    var line: String {
        [mode, topic].compactMap { $0?.meaningful }.joined(separator: " · ").nilIfEmpty ?? "Számonkérés"
    }
}

// MARK: - Parts of the lists

/// The first row of a list that shows what an earlier sync downloaded: a row, not a bar over the list, which
/// smeared the page's large title.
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

    /// A list pulled down. The sync isn't the list's own: with nothing downloaded yet the list becomes a skeleton as it starts,
    /// and SwiftUI cancels the pull with the list it took away.
    func pulled() async { await Task { await refresh() }.value }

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
                if isEmpty && status != .loading {  // loading: the list is a skeleton
                    ContentUnavailableView {
                        Label(ListState.emptyTitle(empty, failed: failed), systemImage: failed ? ListState.failedSymbol : image)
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

/// The chevron a List draws after a NavigationLink, for a row that opens something else.
struct Disclosure: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }
}

extension AnyLayout {
    /// A row's words with its badge beside them; under them at the largest text, where the words need the width.
    static func beside(_ size: DynamicTypeSize) -> AnyLayout {
        size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
    }
}
