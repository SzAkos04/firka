import SwiftUI

// Writing to teachers (KRÉTA only): drafts, sending, the sent messages. What goes over the wire is in KretaProvider.
// A sent message can't be taken back: it goes out only by the button, once, and never again by itself.

/// Someone the student may write to.
struct Recipient: Hashable, Identifiable, Sendable {
    var id: Int
    var name: String
    var kind: CimzettTipus

    /// The one a message came from, by name (the inbox gives no id); nobody when two share it: the student picks then.
    static func named(_ name: String?, in all: [Recipient]) -> Recipient? {
        guard let name = name?.trimmed.nilIfEmpty else { return nil }
        let same = all.filter { $0.name.compare(name, options: .caseInsensitive, locale: .hu) == .orderedSame }
        return Set(same.map(\.id)).count == 1 ? same.first : nil
    }

    static func search(_ text: String, in all: [Recipient]) -> [Recipient] {
        let q = text.trimmed
        return q.isEmpty ? all : all.filter { $0.name.localizedStandardContains(q) || $0.name.renamedTeacher.localizedStandardContains(q) }
    }
}

struct MessageDraft: Equatable, Sendable {
    var recipients: [Recipient] = []
    var subject = ""
    var text = ""

    var canSend: Bool { !recipients.isEmpty && !subject.trimmed.isEmpty && !text.trimmed.isEmpty }
    /// As shown in the app (renames included); KRÉTA gets its own names.
    var names: String { recipients.map(\.name.renamedTeacher).joined(separator: ", ") }

    mutating func toggle(_ r: Recipient) {
        if recipients.contains(where: { $0.id == r.id }) { recipients.removeAll { $0.id == r.id } } else { recipients.append(r) }
    }
    static func replySubject(_ title: String) -> String { title.lowercased().hasPrefix("re:") ? title : "Re: " + title }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum MessageError: LocalizedError {
    /// The school doesn't let its students (or parents) write.
    case notAllowed
    case refused
    /// It left the phone, but no readable answer came: nobody knows.
    case maybeSent
    case unsupported

    var errorDescription: String? {
        switch self {
        case .notAllowed: "Az iskolád nem engedélyezte az üzenetküldést a KRÉTÁ-ban."
        case .refused: "A KRÉTA nem fogadta el az üzenetet. Ellenőrizd a címzetteket és a szöveget, majd próbáld újra."
        case .maybeSent: "Lehet, hogy elment. Nézd meg az elküldöttek között, mielőtt újra elküldöd."
        case .unsupported: "Ezzel a fiókkal nem lehet üzenetet írni."
        }
    }
}

/// The unsent messages. In memory only, and only for the student they were written by (`AppStore.account`): another account's
/// wait with it while it's parked, and a logout drops them.
@MainActor @Observable final class Outbox {
    static let shared = Outbox()

    struct Entry {
        var draft = MessageDraft()
        /// The draft as it opened: until it differs, nobody wrote anything.
        var start = MessageDraft()
        var sending = false
        /// Why the last try failed.
        var note: String?
        var unsure: Bool { note == MessageError.maybeSent.errorDescription }
        /// Asked before it goes; nil: it goes at the tap.
        var question: String? {
            unsure ? "Lehet, hogy már elment. Elküldöd újra?" : draft.recipients.count > 1 ? "Elküldöd \(draft.recipients.count) címzettnek?" : nil
        }
    }
    private struct Box {
        var account = AppStore.account
        /// By the message replied to; "" is the new message's.
        var entries: [String: Entry] = [:]
        var recipients: [Recipient]?
    }
    private var saved = Box()
    /// This login's box: another's reads as empty, and goes at the first change.
    private var box: Box {
        get { saved.account == AppStore.account ? saved : Box() }
        set { saved = newValue }
    }

    /// The parked accounts' boxes.
    private var parked: [UUID: Box] = [:]

    func reset() { (saved, parked) = (Box(), [:]) }

    /// Another account is active (`AppStore.account` is new already), and has its own box back.
    /// - parked: the previous one's id; nil: it logged out.
    func switched(from old: String?, parked id: UUID?, to next: UUID?) {
        if let id, saved.account == old {
            interrupt()
            parked[id] = saved
        }
        saved = next.flatMap { parked.removeValue(forKey: $0) } ?? Box()
        saved.account = AppStore.account
    }

    func forget(_ id: UUID) { parked[id] = nil }

    /// One on its way under the old login gets no answer here any more, so nobody knows whether it went.
    private func interrupt() {
        for (id, e) in saved.entries where e.sending {
            (saved.entries[id]!.sending, saved.entries[id]!.note) = (false, MessageError.maybeSent.errorDescription)
        }
    }

    /// The same student logged in again (an expired login): the drafts stay.
    func relogged(from old: String?) {
        guard saved.account == old else { return }
        saved.account = AppStore.account
        interrupt()
    }

    /// Where messages go from this account; nil: nothing of writing shows. The demo's contacts nothing.
    static func school(_ store: AppStore) -> SchoolProvider? {
        if store.data.university { return nil }
        #if DEBUG
        if store.isDemo { return DemoMail.shared }
        #endif
        return store.provider
    }

    var recipients: [Recipient]? { box.recipients }

    /// The draft, or a fresh one: a reply starts with its subject and, once the recipients are known, the sender.
    func entry(_ id: String, _ data: Snapshot) -> Entry {
        if let e = box.entries[id] { return e }
        guard let title = data.messages.first(where: { $0.id == id })?.title else { return Entry() }
        let sender = Recipient.named(data.messageList.first { $0.id == id }?.author, in: recipients ?? [])
        let start = MessageDraft(recipients: sender.map { [$0] } ?? [], subject: MessageDraft.replySubject(title))
        return Entry(draft: start, start: start)
    }

    /// Drafts somebody changed anything in, for the messages list.
    var drafts: [(id: String, entry: Entry)] {
        box.entries.filter { $0.value.draft != $0.value.start || $0.value.note != nil }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    func edit(_ id: String, _ draft: MessageDraft, _ data: Snapshot) {
        var e = entry(id, data)
        guard !e.sending, e.draft != draft else { return }
        e.draft = draft
        box.entries[id] = e
    }

    func discard(_ id: String) {
        if box.entries[id]?.sending != true { box.entries[id] = nil }
    }

    func loadRecipients(_ store: AppStore) async throws {
        guard let school = Self.school(store) else { throw MessageError.unsupported }
        let account = AppStore.account
        do {
            let all = try await school.recipients()
            guard AppStore.account == account else { return }
            box.recipients = all
            // a reply begun before the sender could be found
            for (id, e) in box.entries where e.draft.recipients.isEmpty && !e.sending && !id.isEmpty {
                if let r = Recipient.named(store.data.messageList.first(where: { $0.id == id })?.author, in: all) {
                    box.entries[id]?.draft.recipients = [r]
                    box.entries[id]?.start.recipients = [r]
                }
            }
        } catch {
            if !isCancellation(error) { log.error("recipients failed: \(logSummary(error), privacy: .public)") }
            store.reauthIfExpired(error, account: account)
            throw error
        }
    }

    /// Sends the draft, once: a second tap finds it on its way. True: it's sent and the draft is gone; otherwise the
    /// draft stays with its note. Run it in a task of its own, which the page closing doesn't cancel.
    func send(_ id: String, _ store: AppStore) async -> Bool {
        guard var e = box.entries[id], !e.sending, e.draft.canSend, let school = Self.school(store) else { return false }
        let account = AppStore.account, draft = e.draft, name = store.data.studentName
        (e.sending, e.note) = (true, nil)
        box.entries[id] = e
        do {
            // the answer is waited for in the background too: lost, nobody would know whether it went
            try await Renewal.hold { try await school.send(draft, from: name, account: account) }
            guard AppStore.account == account else { return false }
            box.entries[id] = nil
            return true
        } catch {
            log.error("message not sent: \(logSummary(error), privacy: .public)")
            guard AppStore.account == account else { return false }
            (e.sending, e.note) = (false, (error as? MessageError)?.errorDescription ?? "Az üzenet nem ment el. " + AppStore.message(for: error))
            box.entries[id] = e
            store.reauthIfExpired(error, account: account)
            return false
        }
    }
}

// MARK: - Screens

/// What opens from the messages list and from a message.
enum MessagePage: Hashable {
    /// The message replied to; "" for a new one.
    case compose(String)
    case recipients(String)
    case sent
    case sentMessage(Message)

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .compose(let id): ComposeView(id: id)
        case .recipients(let id): RecipientPicker(id: id)
        case .sent: SentList()
        case .sentMessage(let m): MessageDetail(message: m, sent: true)
        }
    }
}

struct ComposeView: View {
    let id: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var account = AppStore.account
    @State private var confirmSend = false
    @State private var confirmDiscard = false
    @State private var sent = false
    @State private var failure: String?
    /// Where the keyboard begins on the screen.
    @State private var keyboardTop = CGFloat.infinity
    private var outbox: Outbox { .shared }

    /// A field's last change after a logout mustn't land in the next account's draft.
    private var draft: Binding<MessageDraft> {
        Binding { outbox.entry(id, store.data).draft } set: { if AppStore.account == account { outbox.edit(id, $0, store.data) } }
    }

    var body: some View {
        let entry = outbox.entry(id, store.data)
        ThemeForm {
            if let note = entry.note {
                Section {
                    StaleRow(note: note, id: "composeNote")
                    if entry.unsure { NavigationLink("Elküldött üzenetek", value: MessagePage.sent) }
                }
            }
            Section {
                NavigationLink(value: MessagePage.recipients(id)) {
                    LabeledContent("Címzett") { Text(entry.draft.names.nilIfEmpty ?? "Válassz") }
                }
                .accessibilityIdentifier("composeRecipients")
                TextField("Tárgy", text: draft.subject, prompt: Text("Tárgy").foregroundStyle(.second)).accessibilityIdentifier("composeSubject")
            }
            Section {
                TextField("Üzenet", text: draft.text, prompt: Text("Üzenet").foregroundStyle(.second), axis: .vertical).lineLimit(8...).accessibilityIdentifier("composeText")
            } header: { GroupGap() }
            if outbox.drafts.contains(where: { $0.id == id }) {
                Section {
                    Button(role: .destructive) { letGo(); confirmDiscard = true } label: { DestructiveLabel("Piszkozat törlése") }.accessibilityIdentifier("composeDiscard")
                        .confirmationDialog("Törlöd a piszkozatot?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("Törlés", role: .destructive) { outbox.discard(id); dismiss() }
                            Button("Mégse", role: .cancel) {}
                        }
                } header: { GroupGap() }
            }
        }
        .disabled(entry.sending)
        .halfTitle(id.isEmpty ? "Új üzenet" : "Válasz", crowded: true)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(entry.sending)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if entry.sending {
                    ProgressView().accessibilityLabel("Küldés folyamatban")
                } else {
                    Button("Küldés") { letGo(); if entry.question != nil { confirmSend = true } else { send() } }
                        .accentAction().disabled(!entry.draft.canSend).accessibilityIdentifier("composeSend")
                }
            }
        }
        .alert(entry.question ?? "", isPresented: $confirmSend) {
            Button("Küldés", action: send)
            Button("Mégse", role: .cancel) {}
        } message: { Text(entry.draft.names) }
        .alert("Az üzenet elment", isPresented: $sent) { Button("OK") { dismiss() } }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK") {} }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
            keyboardTop = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.minY ?? .infinity
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { n in
            if let text = n.object as? UITextView { Task { showCaret(text) } }  // once the field has grown
        }
        // a new login of the same student keeps the screens, but not the draft
        .onChange(of: store.needsReauth) { if AppStore.account != account { dismiss() } }
        .task { if !id.isEmpty, outbox.recipients == nil { try? await outbox.loadRecipients(store) } }
    }

    /// The keyboard goes before an alert comes: iOS gives it back to the field as the alert closes, and with this page on its way out
    /// it stayed over the next ones, the tab bar under it.
    private func letGo() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }

    /// The line being written, above the keyboard: SwiftUI brings a field there as it is tapped, but doesn't follow it as it grows.
    private func showCaret(_ text: UITextView) {
        guard let window = text.window, let caret = text.selectedTextRange?.end,
              let list = sequence(first: text as UIView, next: \.superview).first(where: { $0 !== text && $0 is UIScrollView }) as? UIScrollView else { return }
        // not scrollRectToVisible: the list's insets know nothing of the keyboard
        let under = text.convert(text.caretRect(for: caret), to: window).maxY + 12 - keyboardTop
        if under > 0, under.isFinite { list.contentOffset.y += under }
    }

    private func send() {
        Task {
            sent = await outbox.send(id, store)
            // an expired login brings its own page
            if !sent, !store.needsReauth, AppStore.account == account { failure = outbox.entry(id, store.data).note }
        }
    }
}

struct RecipientPicker: View {
    let id: String
    @Environment(AppStore.self) private var store
    @State private var account = AppStore.account
    @State private var search = ""
    @State private var failure: String?
    private var outbox: Outbox { .shared }

    var body: some View {
        let loading = outbox.recipients == nil && failure == nil
        let all = loading ? Skeleton.recipients : outbox.recipients ?? [], found = loading ? all : Recipient.search(search, in: all), draft = outbox.entry(id, store.data).draft
        ThemeList {
            ForEach(CimzettTipus.writable, id: \.kod) { kind in
                let rows = found.filter { $0.kind.kod == kind.kod }
                if !rows.isEmpty { Section(kind.title) { ForEach(rows) { row($0, draft) } } }
            }
        }
        .skeleton(loading)
        .overlay {
            if let failure, all.isEmpty {
                ContentUnavailableView {
                    Label("Nem sikerült betölteni a címzetteket", systemImage: ListState.failedSymbol)
                } description: { Text(failure) } actions: {
                    Button("Újrapróbálás") { Task { await load() } }.buttonStyle(.bordered).accessibilityIdentifier("recipientsRetry")
                }
            } else if !loading && found.isEmpty {
                ContentUnavailableView(all.isEmpty ? "Nincs választható címzett" : "Nincs találat", systemImage: "person.slash")
            }
        }
        .keyboardOverList()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Keresés")
        .navigationTitle("Címzettek")
        .navigationBarTitleDisplayMode(.inline)
        .task { if outbox.recipients == nil { await load() } }
    }

    private func row(_ r: Recipient, _ draft: MessageDraft) -> some View {
        let on = draft.recipients.contains { $0.id == r.id }, shown = r.name.renamedTeacher
        return Button {
            guard AppStore.account == account else { return }
            var d = draft
            d.toggle(r)
            outbox.edit(id, d, store.data)
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(shown)
                    if shown != r.name { Text(r.name).font(.caption).foregroundStyle(.second) }
                }
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(Color.accent).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("recipientRow")
    }

    private func load() async {
        failure = nil
        do { try await outbox.loadRecipients(store) } catch {
            if !isCancellation(error) { failure = (error as? MessageError)?.errorDescription ?? AppStore.message(for: error) }
        }
    }
}

/// Asked for each time it opens: it's where an unsure message is looked for, so never an old list.
struct SentList: View {
    @Environment(AppStore.self) private var store
    @State private var messages: [Message]?
    @State private var failed = false

    var body: some View {
        let loading = messages == nil && !failed
        ThemeList {
            if failed, messages != nil { StaleRow(note: "Nem sikerült frissíteni az elküldött üzeneteket.", id: "sentStale") }
            ForEach(loading ? Skeleton.sample.messageList : messages ?? []) { m in
                NavigationLink(value: MessagePage.sentMessage(m)) { MessageRow(message: m, sender: nil, starred: false, excerpt: !m.html.isEmpty) }
                    .accessibilityIdentifier("sentRow")
            }
        }
        .skeleton(loading)
        .overlay {
            if messages == nil, failed {
                ContentUnavailableView {
                    Label("Nem sikerült betölteni az elküldött üzeneteket", systemImage: ListState.failedSymbol)
                } actions: {
                    Button("Újrapróbálás") { Task { await load() } }.buttonStyle(.bordered).accessibilityIdentifier("sentRetry")
                }
            } else if messages?.isEmpty == true, !failed {
                ContentUnavailableView("Nincs elküldött üzenet", systemImage: "paperplane")
            }
        }
        .navigationTitle("Elküldött")
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        let account = AppStore.account
        do {
            let all = try await Outbox.school(store)?.sentMessages() ?? []
            guard AppStore.account == account else { return }
            (messages, failed) = (all, false)
        } catch where !isCancellation(error) {
            log.error("sent messages failed: \(logSummary(error), privacy: .public)")
            failed = true
            store.reauthIfExpired(error, account: account)
        } catch {}
    }
}
