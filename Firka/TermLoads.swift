import Foundation
import os

/// What the university grades screen shows for the picked term.
enum TermState: Equatable {
    case loading, failed, courses([Grade])

    /// The new (surprise) grades are the current term's: another term's screen doesn't show them or reveal them.
    /// The current term: nothing ever loaded is loading or failed, never an empty term.
    static func current(_ data: Snapshot, loading: Bool) -> TermState {
        if data.updated == nil { return loading ? .loading : .failed }
        return data.courseListUnavailable == true && data.courses.isEmpty ? .failed : .courses(data.courses)
    }

    static func showsNewGrades(picked: String?, current: String?) -> Bool { picked == current }
}

/// The term's part of the screen: a spinner, the courses, "no courses", and a problem line (with the retry button).
struct TermScreen: Equatable {
    var courses: [Grade] = []
    var loading = false
    var empty: String?
    /// Shown with "Újrapróbálás".
    var problem: String?

    static let staleText = "Nem sikerült frissíteni. A korábban letöltött tárgyak láthatók."
}

extension TermScreen {
    /// The current term's screen: after a failed refresh what it shows is from before, as for the other terms.
    static func current(_ data: Snapshot, loading: Bool, syncFailed: Bool) -> TermScreen {
        TermScreen(TermState.current(data, loading: loading), stale: syncFailed)
    }

    /// - stale: the last download attempt failed after these courses came (an empty term included).
    init(_ state: TermState, stale: Bool) {
        switch state {
        case .loading: self.init(loading: true)
        case .failed: self.init(problem: "Nem sikerült betölteni ezt a félévet.")
        case .courses(let c):
            self.init(courses: c, empty: c.isEmpty ? "Nincs tárgy ebben a félévben." : nil, problem: stale ? Self.staleText : nil)
        }
    }
}

/// Other terms' downloads for the grades screen, by term and request order: the newest courses that came stand,
/// a later failure makes them stale, a cancelled one counts for nothing, another account's isn't kept.
@MainActor @Observable final class TermLoads {
    private struct Term { var good: (ticket: Int, courses: [Grade])?; var failed = 0; var out: Set<Int> = [] }
    private var terms: [String: Term] = [:]
    private var asked = 0
    /// Downloads cancelled while out (the term left): not waited for, so picking the term again downloads anew.
    /// Set from the cancelling thread at once; a lock, not the main actor.
    @ObservationIgnored private let cancelled = OSAllocatedUnfairLock(initialState: Set<Int>())
    private var account: String?
    private let currentAccount: () -> String?

    init(account: @escaping () -> String? = { AppStore.account }) {
        currentAccount = account
        self.account = account()
    }

    private func ofAccount(_ id: String) -> Term? { account == currentAccount() ? terms[id] : nil }

    /// Nothing came or is on its way (a failure waits for the retry button).
    func needsLoad(_ id: String) -> Bool {
        guard let t = ofAccount(id) else { return true }
        return t.good == nil && t.failed == 0 && live(t).isEmpty
    }

    private func live(_ t: Term) -> Set<Int> { t.out.subtracting(cancelled.withLock { $0 }) }

    func screen(_ id: String) -> TermScreen {
        guard let t = ofAccount(id) else { return TermScreen(.loading, stale: false) }
        if let good = t.good { return TermScreen(.courses(good.courses), stale: t.failed > good.ticket) }
        // failed, unless a download asked after the failure is on its way (a retry)
        return TermScreen(t.failed > 0 && live(t).allSatisfy { $0 < t.failed } ? .failed : .loading, stale: false)
    }

    func load(_ id: String, _ fetch: () async -> [Grade]?) async {
        if account != currentAccount() { terms = [:]; account = currentAccount() }
        let account = account
        asked += 1
        let ticket = asked
        terms[id, default: Term()].out.insert(ticket)
        let answer = await withTaskCancellationHandler { await fetch() } onCancel: { [cancelled] in
            _ = cancelled.withLock { $0.insert(ticket) }
        }
        defer { _ = cancelled.withLock { $0.remove(ticket) } }
        guard currentAccount() == account else { return }  // logged out or switched meanwhile: not this account's
        // read, change, write back: reading `terms` while writing it is an exclusivity violation
        var t = terms[id] ?? Term()
        t.out.remove(ticket)
        if !Task.isCancelled {  // cancelled: left the screen or the term, it counts for nothing
            if let answer {
                if (t.good?.ticket ?? 0) < ticket { t.good = (ticket, answer) }
            } else {
                t.failed = max(t.failed, ticket)
            }
        }
        terms[id] = t
    }
}
