import SwiftUI

/// A tab's pages. On the iPhone Duo's inner display in two halves, one on each side of the fold: the list, and what is opened from
/// it. Everywhere else one `NavigationStack`, on the same `path`: folding it keeps the page that is open.
struct HalvesView<First: View, Other: View>: View {
    @Binding var path: NavigationPath
    /// Egyebek: a list of things to read (`Halves.pages`) goes to the left half.
    var staying = false
    /// What `other` shows, when the list has a row for it.
    var shown: AnyHashable?
    /// `other` is a page of its own, to go back to: Home's other sections.
    var returns = false
    /// The list; `true`: with the other half beside it.
    @ViewBuilder let list: (Bool) -> First
    /// The right half with nothing opened.
    @ViewBuilder let other: () -> Other
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical
    @State private var width: CGFloat?
    /// The open page is from the list: nothing to go back to.
    @State private var picked = false
    /// What is open, as its page tells it: a path's pages can't be asked for, nor compared.
    @State private var opened: AnyHashable?
    /// The open row tapped again: the path is the same, and without another look at it the left half would keep the push.
    @State private var again = 0

    var body: some View {
        let two = Halves.fit(horizontal, vertical), left = Halves.left(path, staying: staying), depth = path.count - left.count
        HStack(spacing: 0) {
            if two {
                NavigationStack(path: Binding { left } set: { new in
                    // no push: another row's page is in the place of the last one
                    var still = Transaction()
                    still.disablesAnimations = new.count > left.count
                    withTransaction(still) {
                        picked = true
                        again += 1
                        path = new
                    }
                }) { list(true).modifier(InHalf()).pages() }
                    .environment(\.beside, .init(open: depth > 0 ? opened : shown, taps: again))
                    .frame(width: width)
            }
            // one and the same, folded and open: its pages keep what was typed or picked on them
            NavigationStack(path: two ? Binding { Halves.right(path, staying: staying) } set: { new in
                if depth == 0 { picked = false }
                Halves.back(new, in: &path, staying: staying)
            } : $path) {
                Group { if two { other() } else { list(false) } }.pages()
            }
            .environment(\.firstPage, depth == 1 ? Binding { opened } set: { if !Halves.stays($0) { opened = $0 } } : nil)
            .environment(\.noWayBack, two && !returns && depth == 1 && (picked || left.count > 0))
        }
        .environment(\.horizontalSizeClass, two ? .compact : horizontal)  // each is as wide as a phone
        .onGeometryChange(for: CGFloat.self) { ($0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing) / 2 } action: { width = $0 }  // the fold
    }
}

/// Which pages of a path are in which half.
@MainActor enum Halves {
    static func fit(_ horizontal: UserInterfaceSizeClass?, _ vertical: UserInterfaceSizeClass?) -> Bool { horizontal == .regular && vertical == .regular }

    /// Egyebek's lists of things to read one after the other.
    private static let pages: [MoreView.Page] = [.homework, .tests, .messages], lists = pages.map { NavigationPath([$0]) }
    static func stays(_ page: AnyHashable?) -> Bool { (page?.base as? MoreView.Page).map(pages.contains) ?? false }

    static func left(_ path: NavigationPath, staying: Bool = false) -> NavigationPath {
        guard staying, let first = path.first, lists.contains(first) else { return NavigationPath() }
        return first
    }
    /// The left one's list stays under the pages: nothing can be taken from a path's start.
    static func right(_ path: NavigationPath, staying: Bool = false) -> NavigationPath {
        path.count > left(path, staying: staying).count ? path : NavigationPath()
    }
    /// The right stack's new path.
    static func back(_ new: NavigationPath, in path: inout NavigationPath, staying: Bool = false) {
        let left = left(path, staying: staying)
        path = new.count > left.count ? new : left
    }
}

private extension NavigationPath {
    /// Its first page alone; nil: it has none.
    var first: NavigationPath? {
        guard !isEmpty else { return nil }
        var p = self
        p.removeLast(count - 1)
        return p
    }
}

extension EnvironmentValues {
    /// In the left half: what the right one shows.
    @Entry var beside: Beside?
    /// The right half's first page: nothing is under it.
    @Entry fileprivate var noWayBack = false
    @Entry fileprivate var firstPage: Binding<AnyHashable?>?
}

struct Beside: Equatable {
    let open: AnyHashable?, taps: Int
}

extension View {
    /// Every page the app opens, by its value.
    fileprivate func pages() -> some View {
        navigationDestination(for: Lesson.self) { LessonDetail(lesson: $0).page($0) }
            .navigationDestination(for: Grade.self) { GradeDetail(grade: $0).page($0) }
            .navigationDestination(for: Homework.self) { HomeworkDetail(hw: $0).page($0) }
            .navigationDestination(for: AnnouncedTest.self) { TestDetail(test: $0).page($0) }
            .navigationDestination(for: Message.self) { MessageDetail(message: $0).page($0.id) }
            .navigationDestination(for: MessagePage.self) { $0.screen.page($0) }
            .navigationDestination(for: Subject.self) { SubjectView(subject: $0).page($0) }
            .navigationDestination(for: Absence.self) { AbsenceDetail(absence: $0).page($0) }
            .navigationDestination(for: StatsRoute.self) { StatsDestination(route: $0).page($0) }
            .navigationDestination(for: MoreView.Page.self) { $0.screen.page($0) }
            .navigationDestination(for: HomeView.Route.self) { $0.screen.page($0) }
    }

    /// `id`: another row's page in this one's place starts over.
    private func page(_ id: some Hashable) -> some View { modifier(InHalf(id: id)).id(id) }
}

private struct InHalf: ViewModifier {
    var id: AnyHashable?
    @Environment(\.firstPage) private var first
    @Environment(\.noWayBack) private var none
    @Environment(\.beside) private var beside
    func body(content: Content) -> some View {
        content.navigationBarBackButtonHidden(none)
            .onChange(of: first != nil, initial: true) { if let id { first?.wrappedValue = id } }
            .toolbarTitleDisplayMode(beside == nil ? .automatic : .inlineLarge)
            .ignoresSafeArea(.container, edges: beside == nil ? [] : .trailing)  // iOS keeps the left half's pages clear of its bars too, which are at the right one
    }
}

extension View {
    /// A row that opens `value` (a message: its id, as reading it changes it): marked while its page is beside the list, unlike the lesson that is on.
    func opens(_ value: some Hashable) -> some View { modifier(OpenRow(value: value)) }
}

private struct OpenRow<Value: Hashable>: ViewModifier {
    let value: Value
    @Environment(\.beside) private var beside

    func body(content: Content) -> some View {
        if let beside {
            let on = beside.open == AnyHashable(value)
            content.accessibilityAddTraits(on ? .isSelected : [])
                .listRowBackground(CardSlot().overlay { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary, lineWidth: 2).padding(4) } })
        } else {
            content
        }
    }
}

/// The right half before anything is picked.
struct NothingPicked: View {
    var body: some View {
        ContentUnavailableView("Válassz a listából", systemImage: "hand.tap").themedPage()
    }
}
