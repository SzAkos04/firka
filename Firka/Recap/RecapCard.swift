import SwiftUI

/// The way into the year recap: a card on Home until it is opened, then a row at the report card. Nothing while there is no
/// recap; while surprise grades wait, only that they do.
struct RecapCard: View {
    let onHome: Bool
    let now: Date
    /// The one being watched: `recapCover` on the whole screen shows it.
    @Binding var recap: YearRecap?
    @Environment(AppStore.self) private var store

    var body: some View {
        let entry = RecapEntry.state(store.data, hidden: store.hiddenGrades, now: now, opened: OwnMarks.shared.recapOpened)
        if entry != .none, Self.shows(onHome: onHome, year: YearRecap.year(store.data), opened: OwnMarks.shared.recapOpened) {
            Section {
                switch entry {
                case .none: EmptyView()
                case .unrevealed(let count):
                    label("Kész az éved összefoglalója", "Előbb fedd fel az új jegyeidet: még \(count) vár rád.")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("recapWaits")
                case .ready:
                    Button { recap = YearRecap.make(store.data, visible: store.visibleGrades) } label: {
                        HStack(spacing: 12) {
                            label("Az éved", "Jegyek, csúcsok és mélypontok. Nézd végig, milyen volt!")
                            Spacer(minLength: 0)
                            Image(systemName: "play.fill").font(.title2).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recapOpen")
                }
            }
            .foregroundStyle(.white)
            .listRowBackground(RecapPage.intro.gradient.fill)
        }
    }

    static func shows(onHome: Bool, year: String?, opened: String?) -> Bool { !onHome || year != opened }

    private func label(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.title2, design: .rounded, weight: .heavy))
            Text(text).font(.subheadline)
        }
        .padding(.vertical, 6)
    }
}

/// The story over the screen whose list has the card. Not on the card itself: presented from a list's row it starts over as
/// soon as it opens a sheet of its own (sharing).
private struct RecapCover: ViewModifier {
    @Binding var recap: YearRecap?
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(get: { recap != nil }, set: { if !$0 { recap = nil } })) {
            // marked as opened only once it is closed: the card goes with that
            OwnMarks.shared.recapOpened = YearRecap.year(store.data)
        } content: {
            if let recap { RecapPlayer(recap: recap) { self.recap = nil } }
        }
    }
}

extension View {
    func recapCover(_ recap: Binding<YearRecap?>) -> some View { modifier(RecapCover(recap: recap)) }
}
