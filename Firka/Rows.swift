import SwiftUI

// MARK: - Rows used on several screens

struct LessonRow: View {
    let lesson: Lesson
    var active = false
    /// The test announced for it, shown as a line of its own.
    var test: AnnouncedTest?
    /// Home: the lesson is over, so is its test; no mark for it.
    var testOver = false
    /// Hidden by the student, shown by "Mutasd".
    var hidden = false
    /// The number's circle grows with it.
    @ScaledMetric(relativeTo: .headline) private var circle = 28.0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // the substitute in the teacher's place; a missing teacher or room leaves no gap
        let teacher: String? = lesson.substitute ?? lesson.teacher
        let room: String? = lesson.room?.knownRoom.map { $0.roomLabel }.map { $0.count > 16 ? $0 : $0.unbroken }  // "7-es terem", not a bare "7"
        let details: String = [lesson.status, teacher?.renamedTeacher.meaningful, room].compactMap { $0 }.joined(separator: " · ")
        let titleColor: Color = lesson.cancelled ? .cancelled : lesson.substitute != nil ? .substituted : .primary
        let numberBackground: Color = (active ? Color.accent : Color.secondary).opacity(0.18)
        // a test is linked but not loaded (and not over): a mark of its own
        let bareTestMark: Bool = test == nil && lesson.testID != nil && !testOver
        let number = Group {
            // a university class has no lesson number: an icon instead of an empty circle
            if let n = lesson.number { Text("\(n)") } else { Image(systemName: "book.closed").font(.caption) }
        }
        .font(.headline.monospacedDigit())
        .frame(width: circle, height: circle)
        .background(numberBackground, in: Circle())
        let marks = [bareTestMark ? ("exclamationmark.bubble.fill", Color.red) : nil, lesson.homeworkID != nil ? ("house.fill", .blue) : nil].compactMap { $0 }
        let name = Text(lesson.title)
            .font(.body.weight(active ? .bold : .regular))
            .strikethrough(lesson.cancelled)
            .foregroundStyle(titleColor)
        let words = VStack(alignment: .leading, spacing: 2) {
            // at the largest sizes the marks follow the name: beside the times they cut them to "8:00–…"
            typeSize.isAccessibilitySize ? marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.0)).foregroundStyle($1.1))") } : name
            if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(.secondary) }
            if let t = test {
                // an inline image, not a Label: in a List row a Label's icon moves the row's separator
                Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t.line)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.unjustified)  // the red that passes contrast
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Group {
            if typeSize.isAccessibilitySize {
                // beside each other nothing would keep its width: the name under the number, the times on a line of their own
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) { number; Text(lesson.span).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6) }
                    words
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            } else {
                HStack(spacing: 12) {
                    number
                    words.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // every row's line from its name, whatever the number
                    ForEach(marks, id: \.0) { Image(systemName: $0.0).foregroundStyle($0.1) }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(lesson.start.time)
                        Text(lesson.end.time).foregroundStyle(.secondary)
                    }
                    .font(.subheadline.monospacedDigit())
                    .fixedSize()
                }
            }
        }
        .accessibilityElement(children: .combine)
        // subject, state, time, room, then the test shown in the row; the icons as their own words
        .accessibilityLabel(lesson.spokenRow(hidden: hidden, test: test))
        .accessibilityValue(lesson.spokenMarks(test: bareTestMark))
    }
}

struct GradeRow: View {
    let grade: Grade
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // text grades ("Nem írt" etc.) only have a short "-" badge, so spell them out here
        let details = [grade.level == nil ? grade.text : nil, grade.topic ?? grade.mode ?? grade.kindText].compactMap { $0 }.joined(separator: " · ")
        let badge = GradeBadge(text: grade.display, grade: grade.level)
        let when = Group {
            Text(grade.date.hu("MMMd").unbroken)
            if let w = grade.weight, w != 100 { Text("\(w)%") }
            if !grade.isMidYear { Text(grade.kindText ?? "") }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        if typeSize.isAccessibilitySize {
            // beside each other the name would break into pieces: it gets the row's width, the day goes by the badge
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    badge
                    VStack(alignment: .leading, spacing: 0) { when }.accessibilitySortPriority(-1)  // said last, as at ordinary sizes
                }
                Text(grade.subject.name).font(.body)  // wide enough for iOS to hyphenate a long word properly
                Text(details).font(.caption).foregroundStyle(.secondary)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        } else {
            HStack(spacing: 12) {
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(grade.subject.name).font(.body)
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
    @Environment(AppStore.self) private var store

    var body: some View {
        let now = HomeLogic.now(Date())
        let when = HomeLogic.testWhen(test, lessons: store.knownLessons, verified: store.trustedWeeks(at: now), now: now)
        VStack(alignment: .leading, spacing: 2) {
            Text(test.subject.name)
            Text(test.line).font(.caption).foregroundStyle(.secondary)
            Text(when).font(.caption).foregroundStyle(when.hasSuffix(Lesson.testCancelled) ? Color.cancelled : .primary)
                .accessibilityIdentifier("testWhen")
        }
    }
}

struct HomeworkRow: View {
    let hw: Homework
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // the day beside the subject; under it at the largest text, so a long name keeps its width
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(hw.subject.name)
                Text((hw.html ?? "").strippingTags).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let state = OwnMarks.shared.homeworkState(hw) {
                Label(state, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.secondary)
            } else {
                // relative, by Budapest's days ("Holnap"); the date stays on its page
                let due = HomeLogic.dayText(hw.due, now: HomeLogic.now(Date()))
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
