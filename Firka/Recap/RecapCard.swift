import SwiftUI

/// The way into the year recap: a card on Home until it is opened, then a row at the report card. Nothing while there is no
/// recap; while surprise grades wait, only that they do.
struct RecapCard: View {
    let onHome: Bool
    let now: Date
    @Environment(AppStore.self) private var store
    @State private var recap: YearRecap?

    var body: some View {
        let entry = RecapEntry.state(store.data, hidden: store.hiddenGrades, now: now, opened: OwnMarks.shared.recapOpened)
        if entry != .none, recap != nil || Self.shows(onHome: onHome, year: YearRecap.year(store.data), opened: OwnMarks.shared.recapOpened) {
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
            // marked as opened only once it is closed: the card it is presented from goes with that
            .fullScreenCover(isPresented: Binding(get: { recap != nil }, set: { if !$0 { recap = nil } }), onDismiss: opened) {
                if let recap { RecapPlayer(recap: recap) { self.recap = nil } }
            }
        }
    }

    static func shows(onHome: Bool, year: String?, opened: String?) -> Bool { !onHome || year != opened }

    private func opened() { OwnMarks.shared.recapOpened = YearRecap.year(store.data) }

    private func label(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.title2, design: .rounded, weight: .heavy))
            Text(text).font(.subheadline)
        }
        .padding(.vertical, 6)
    }
}
