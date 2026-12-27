import SwiftUI

/// The way into the year recap: on top of Home until the next school year, and at the report card. Nothing while there is no
/// recap; while surprise grades wait, only that they do.
struct RecapCard: View {
    let onHome: Bool
    let now: Date
    /// The one being watched: `recapCover` on the whole screen shows it.
    @Binding var recap: YearRecap?
    @Environment(AppStore.self) private var store

    var body: some View {
        let entry = RecapEntry.state(store.data, hidden: store.hiddenGrades, now: now, opened: OwnMarks.shared.recapOpened)
        if entry != .none, Self.shows(onHome: onHome, year: YearRecap.year(store.data), now: now) {
            Section {
                switch entry {
                case .none: EmptyView()
                case .unrevealed(let count):
                    RecapCardWords(title: "Kész az éved összefoglalója", text: "Előbb fedd fel az új jegyeidet: még \(count) vár rád.")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("recapWaits")
                case .ready:
                    Button { recap = YearRecap.make(store.data, visible: store.visibleGrades, syncFailed: store.syncFailed) } label: { RecapCardFace() }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())  // the cards reach the row's edge
                        .accessibilityIdentifier("recapOpen")
                }
            }
        }
    }

    /// Final grades can stay in KRÉTA for good, as for someone who has left the school: the date ends it on Home.
    static func shows(onHome: Bool, year: String?, now: Date) -> Bool { !onHome || year == YearRecap.schoolYear(now) }
}

private struct RecapCardWords: View {
    let title: String, text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).themeFont(20, .heavy, as: .title2)
            Text(text).font(.subheadline).foregroundStyle(.second)
        }
        .padding(.vertical, 6)
    }
}

/// The way in: a row of the theme's own, with the hand of grades the story opens with looking out of its lower edge.
struct RecapCardFace: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let edge = theme.style.rowInsets?.leading ?? 20, hand = !typeSize.isAccessibilitySize  // the largest text needs the whole row
        RecapCardWords(title: "Az éved", text: "Nézd végig, milyen volt!")
            .padding(.leading, edge).padding(.trailing, hand ? 174 : edge).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .overlay(alignment: .bottomTrailing) {
                if hand {
                    ZStack { ForEach(1...5, id: \.self) { RecapPlayingCard(grade: $0, height: 88) } }
                        .padding(.trailing, 68).offset(y: 24)
                        .accessibilityHidden(true)
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

/// The story over the screen whose list has the card. Not on the card itself: presented from a list's row it starts over as
/// soon as it opens a sheet of its own (sharing).
private struct RecapCover: ViewModifier {
    @Binding var recap: YearRecap?
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        // what the last sync corrected or took away is neither told nor shared on
        // a failed one brought nothing: the open story goes on
        let fresh = recap == nil || store.syncFailed ? recap : YearRecap.make(store.data, visible: store.visibleGrades)
        content.fullScreenCover(isPresented: Binding(get: { recap != nil }, set: { if !$0 { recap = nil } })) {
            // a final grade corrected later doesn't take the opened one away
            OwnMarks.shared.recapOpened = YearRecap.year(store.data)
        } content: {
            // other pages: the story from the start
            if let recap { RecapPlayer(recap: recap) { self.recap = nil }.id(recap.pages) }
        }
        .onChange(of: fresh) { if recap != nil { recap = fresh } }
    }
}

extension View {
    func recapCover(_ recap: Binding<YearRecap?>) -> some View { modifier(RecapCover(recap: recap)) }
}
