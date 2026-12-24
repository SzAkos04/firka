import SwiftUI

/// Swipe left / long-press on a lesson row: hide it (asking for which scope), or show a hidden one again.
struct HideLessonActions: ViewModifier {
    let lesson: Lesson
    @Environment(AppStore.self) private var store
    @State private var asking = false

    func body(content: Content) -> some View {
        let hidden = HiddenLessons.shared.isHidden(lesson)
        content
            .swipeActions(edge: .trailing) {
                if hidden {
                    Button { set { HiddenLessons.shared.unhide(lesson) } } label: { Label("Visszaállítás", systemImage: "eye") }
                        .tint(Color.accent)
                } else {
                    Button { asking = true } label: { Label("Elrejtés", systemImage: "eye.slash") }
                        .tint(.gray)
                }
            }
            .contextMenu {
                if hidden {
                    Button { set { HiddenLessons.shared.unhide(lesson) } } label: { Label("Visszaállítás", systemImage: "eye") }
                } else {
                    Button { asking = true } label: { Label("Elrejtés…", systemImage: "eye.slash") }
                }
            }
            .hideLessonDialog(lesson, isPresented: $asking)
    }

    /// Change the rules, then refresh what's built from them outside the app.
    private func set(_ change: () -> Void) {
        withAnimation { change() }
        store.lessonsChanged()
    }
}

extension View {
    func hideLessonActions(_ lesson: Lesson) -> some View { modifier(HideLessonActions(lesson: lesson)) }
    func hideLessonDialog(_ lesson: Lesson, isPresented: Binding<Bool>) -> some View {
        modifier(HideLessonDialog(lesson: lesson, isPresented: isPresented))
    }
}

/// "Which lessons?" sheet shared by the row actions and the lesson detail button.
struct HideLessonDialog: ViewModifier {
    let lesson: Lesson
    @Binding var isPresented: Bool
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.confirmationDialog("\(lesson.title) elrejtése", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Csak ez az óra (\(lesson.start.hu("MMMd")))") { apply { HiddenLessons.shared.hide(.once, lesson) } }
            Button("Minden héten: \(lesson.start.hu("EEEE")) \(lesson.number.map { "\($0). óra" } ?? lesson.start.time)") {
                apply { HiddenLessons.shared.hide(.weekly, lesson) }
            }
            Button("A tantárgy összes órája") { apply { HiddenLessons.shared.hide(.subject, lesson) } }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("Az elrejtés csak a Firkában érvényes: az óra eltűnik az órarendből, a kezdőlapról, a widgetből és az értesítésekből.")
        }
    }

    private func apply(_ change: () -> Void) {
        withAnimation { change() }
        store.lessonsChanged()
    }
}

/// "Elrejtve · Visszavonás" for a few seconds after hiding: takes back just that rule.
struct UndoHideBanner: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let rule = HiddenLessons.shared.undoable {
            HStack {
                Text("Óra elrejtve").foregroundStyle(.secondary)
                Spacer()
                Button("Visszavonás") {
                    withAnimation { HiddenLessons.shared.undo(rule) }
                    store.lessonsChanged()
                }
                .accentAction()
                .bold()
            }
            .padding(.horizontal).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal).padding(.bottom, 6)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .task(id: rule) {
                // AUD-024 VoiceOver says it once the dialog is gone, and has longer to get to the button
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { AccessibilityNotification.Announcement("Óra elrejtve, a képernyő alján visszavonható.").post() }  // not once taken back
                try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 20 : 5))
                if HiddenLessons.shared.undoable == rule { withAnimation { HiddenLessons.shared.undoable = nil } }
            }
        }
    }
}

/// Button on the lesson detail screen.
struct HideLessonButton: View {
    let lesson: Lesson
    @Environment(AppStore.self) private var store
    @State private var asking = false

    var body: some View {
        if HiddenLessons.shared.isHidden(lesson) {
            Button("Óra visszaállítása az órarendbe") {
                withAnimation { HiddenLessons.shared.unhide(lesson) }
                store.lessonsChanged()
            }
            .accentAction()
        } else {
            Button("Óra elrejtése…") { asking = true }.accentAction()
                .hideLessonDialog(lesson, isPresented: $asking)
        }
    }
}

/// "N elrejtett óra · Mutasd" under a day's lessons, a section of its own: a clear row in theirs squared their card's lower
/// corners (AUD-022).
struct HiddenFooter: View {
    let count: Int
    @Binding var showing: Bool

    var body: some View {
        if count > 0 {
            Section {
                Button { withAnimation { showing.toggle() } } label: {
                    (Text("\(count) elrejtett óra · ").foregroundStyle(.secondary)
                     + Text(showing ? "Bezárás" : "Mutasd").foregroundStyle(Color.accent))
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
            .listSectionSpacing(0)  // right under the card, as part of the day
        }
    }
}

/// Egyebek › Elrejtett órák: every rule, and the way back. Not iOS's red delete, which looks like deleting the lesson (AUD-025).
struct HiddenLessonsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let h = HiddenLessons.shared
        List {
            Section {
                ForEach(h.rules) { r in
                    let restore = Button {
                        withAnimation { h.undo(r) }
                        store.lessonsChanged()
                    } label: { Label("Visszaállítás", systemImage: "eye") }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Renames.shared.subject(r.subject))
                        Text(r.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .swipeActions(edge: .trailing) { restore.tint(Color.accent) }
                    .contextMenu { restore }
                }
            } footer: {
                if !h.rules.isEmpty {
                    Text("Balra húzva vagy nyomva tartva visszaállíthatod az órát az órarendbe.").accessibilityIdentifier("hiddenLessonsHint")
                }
            }
        }
        .overlay {
            if h.rules.isEmpty {
                ContentUnavailableView("Nincs elrejtett óra", systemImage: "eye",
                                       description: Text("Ha egy óra szerepel az órarendben, de nem tartják meg, balra húzva elrejtheted."))
            }
        }
        .navigationTitle("Elrejtett órák")
    }
}
