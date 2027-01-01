import SwiftUI

struct MessagesList: View {
    @Environment(\.theme) private var theme
    @Environment(AppStore.self) private var store
    @State private var filter = MessageFilter.all
    @State private var search = ""
    @State private var readFilter = MessageReadFilter.all
    @State private var sender: String?
    @State private var starredOnly = false

    var body: some View {
        let data = store.shown
        let all = data.messages
        let unread = all.count(where: \.unread)  // as `unreadCount`
        let stars = data.starredMessageIDs ?? []
        let authors = Dictionary(data.messageList.compactMap { m in m.author.map { (m.id, $0) } },
                                 uniquingKeysWith: { first, _ in first })
        let senders = Message.senderOrder(Set(authors.values))
        let selectedSender = sender.flatMap { senders.contains($0) ? $0 : nil }
        // the shapes stay whatever is typed or picked over them
        let messages = store.firstSync ? all : filter.apply(all, search: search).filter { m in
            readFilter.includes(m) && (!starredOnly || stars.contains(m.id)) &&
                (selectedSender == nil || authors[m.id] == selectedSender)
        }
        let choices = MessageFilter.choices(university: data.university)
        let unloaded = MessageFilter.unloaded(data.messageSources, university: data.university)
        let stale = MessageFilter.stale(data.failed, loaded: data.messageSources, university: data.university)
        let staleNote = all.isEmpty ? nil : MessageFilter.staleNote(stale, syncFailed: store.syncFailed)
        // cached and not refreshed isn't a confirmed empty mailbox
        let loaded = !data.messageSources.isEmpty && (stale.isEmpty && !store.syncFailed || !all.isEmpty)
        let writes = Outbox.school(store) != nil
        let active = MessageFilter.summary(read: readFilter, starred: starredOnly, sender: selectedSender?.renamedTeacher)
        ThemeList(spacing: .compact) {
            // its own section: the messages' card keeps all four rounded corners
            if !all.isEmpty || !choices.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        if !all.isEmpty {
                            HStack {
                                Text(MessageFilter.unreadLine(unread)).font(.subheadline).foregroundStyle(.second)
                                    .accessibilityIdentifier("unreadMessageCount")
                                Spacer()
                                if let active {
                                    // what's on, and one tap to clear it all
                                    Button(action: clearFilters) {
                                        Label(active, systemImage: "xmark.circle.fill").labelStyle(TrailingIcon())
                                            .font(.footnote).lineLimit(1)
                                    }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                                    .accessibilityLabel("Szűrő: \(active). Szűrők törlése")
                                    .accessibilityIdentifier("activeMessageFilters")
                                }
                            }
                            .frame(minHeight: 30)  // the chip's height: the picker doesn't jump when a filter goes on or off
                            .padding(.horizontal, 20)  // in line with the rows' text
                        }
                        if !choices.isEmpty {
                            Picker("Forrás", selection: $filter) {
                                ForEach(choices, id: \.self) { Text($0.rawValue) }
                            }
                            .pickerStyle(.segmented)
                            .wholeSegments()
                            .unredacted()  // its words are known
                            .padding(.horizontal, theme.style.edge)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            // under a search only what it finds
            if writes, search.isEmpty {
                Section {
                    NavigationLink(value: MessagePage.sent) { Label("Elküldött", systemImage: "paperplane") }.opens(MessagePage.sent)
                        .accessibilityIdentifier("sentMessages")
                    ForEach(Outbox.shared.drafts, id: \.id) { id, e in
                        NavigationLink(value: MessagePage.compose(id)) {
                            Label("Piszkozat: \(e.draft.subject.nilIfEmpty ?? "Új üzenet")",
                                  systemImage: e.note == nil ? "pencil" : "exclamationmark.triangle")
                        }
                        .accessibilityIdentifier("messageDraft")
                    }
                }
            }
            // a source that never loaded: what's shown isn't all there is (none loaded: the empty state says it)
            if loaded && !unloaded.isEmpty || staleNote != nil {
                Section {
                    if loaded && !unloaded.isEmpty {
                        Label("Nem sikerült betölteni: \(unloaded.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(Color.pending)
                    }
                    // loaded before, not this time: what's shown is from before
                    StaleRow(note: staleNote, id: "messagesStale")
                    if loaded { retry }  // otherwise the empty state's
                }
            }
            Section {
                // in the list, not over it: the source picker and the search stay usable
                if messages.isEmpty {
                    VStack(spacing: 8) {
                        Text(MessageFilter.emptyTitle(anyMessages: !all.isEmpty, search: search,
                                                      starredOnly: starredOnly, anyStarred: all.contains { stars.contains($0.id) },
                                                      unreadOnly: readFilter == .unread, anyUnread: unread > 0,
                                                      narrowed: active != nil, loaded: loaded,
                                                      sourceLoaded: !loaded || filter.source.map(data.messageSources.contains) ?? true))
                            .font(.headline)
                        if !loaded && all.isEmpty { retry }
                        if !search.isEmpty {
                            Button("Keresés törlése") { search = "" }.buttonStyle(.bordered).accessibilityIdentifier("clearMessageSearch")
                        }
                        // the way out of an empty combination, where the eye is (the source stays as picked)
                        if active != nil && !all.isEmpty {
                            Button("Szűrők törlése", action: clearFilters)
                                .buttonStyle(.bordered).accessibilityIdentifier("clearMessageFilters")
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                }
                ForEach(messages) { m in
                    NavigationLink(value: m) { MessageRow(message: m, sender: authors[m.id]?.renamedTeacher, starred: stars.contains(m.id)) }.opens(m.id)
                        .accessibilityIdentifier("messageRow")
                }
            } header: { GroupGap() }
            if NeptunProvider.onlyNewest(all) {
                Section {
                    Text("Csak a legutóbbi \(NeptunProvider.messagePage) Neptun-üzenet jelenik meg.")
                        .font(.footnote).foregroundStyle(.second).listRowBackground(Color.clear)
                }
            }
        }
        .skeleton(store.firstSync)
        .keyboardOverList()
        .searchable(text: $search, prompt: "Keresés")
        .navigationTitle("Üzenetek")
        .toolbar {
            if !all.isEmpty, !store.firstSync {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Group {
                            Picker("Olvasottság", selection: $readFilter) {
                                ForEach(MessageReadFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.inline)
                            Toggle("Csillagozottak", isOn: $starredOnly)
                            if !senders.isEmpty {
                                Picker("Küldő", selection: Binding(get: { selectedSender }, set: { sender = $0 })) {
                                    Text("Mindegyik").tag(nil as String?)
                                    ForEach(senders, id: \.self) { Text($0.renamedTeacher).tag(Optional($0)) }
                                }
                                .pickerStyle(.menu)
                            }
                        }
                        // the app-wide AccentSwitch would make the menu's toggle and pickers dead switches: native here
                        .toggleStyle(.automatic)
                    } label: {
                        Label("Szűrés", systemImage: active == nil ? "line.3.horizontal.decrease.circle"
                                                                    : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityIdentifier("messageFilterMenu")
                }
            }
            if writes {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: MessagePage.compose("")) { Label("Új üzenet", systemImage: "square.and.pencil") }
                        .accessibilityIdentifier("composeMessage")
                }
            }
        }
        .refreshable { await store.pulled() }
    }

    private func clearFilters() { (readFilter, starredOnly, sender) = (.all, false, nil) }

    private var retry: some View {
        Button("Újrapróbálás") { Task { await store.refresh() } }
            .buttonStyle(.bordered).disabled(store.loading).accessibilityIdentifier("messagesRetry")
    }
}

/// Like Mail: who sent it (named as in the sender filter, the role after it), the title, the start of the text.
/// Home's row is this one without the text.
struct MessageRow: View {
    let message: Message
    let sender: String?
    let starred: Bool
    var excerpt = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dot = 8.0

    var body: some View {
        let m = message, large = typeSize.isAccessibilitySize
        let marks = Group {
            if starred {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.accent).accessibilityLabel("Csillagozva")
            }
            if !m.attachments.isEmpty {
                Image(systemName: "paperclip").font(.caption).foregroundStyle(.second).accessibilityLabel("Csatolmány")
            }
            Text(m.shortDate(now: HomeLogic.now(Date())))
                .font(.caption).foregroundStyle(.second)
        }
        VStack(alignment: .leading, spacing: large ? 4 : 1) {
            HStack(alignment: large ? .firstTextBaseline : .center, spacing: 5) {
                if m.unread {
                    Circle().fill(Color.accent).frame(width: dot, height: dot).accessibilityLabel("Olvasatlan")
                        .alignmentGuide(.firstTextBaseline) { [dot] in $0[.bottom] + dot * 0.17 }  // halfway up the letters, not a full stop
                }
                Group {
                    if let sender {
                        Text(sender).font(.subheadline.weight(m.unread ? .bold : .semibold))
                            + Text(m.authorRole.map { " · \($0)" } ?? "").font(.subheadline).foregroundStyle(.second)
                    } else {
                        Text(m.title).font(.subheadline.weight(m.unread ? .bold : .semibold))
                    }
                }
                .lineLimit(large ? nil : 1)
                if !large { Spacer(minLength: 4); marks }
            }
            if sender != nil { Text(m.title).font(.subheadline).lineLimit(large ? nil : 1) }
            if excerpt { Text(m.html.preview).font(.footnote).foregroundStyle(.second).lineLimit(1) }
            // at the largest text on a line of their own: beside the sender they left it a few letters
            if large { HStack(spacing: 8) { marks } }
        }
    }
}

extension String {
    /// A message's text as its one-line preview shows it.
    var preview: String { strippingTags.split(whereSeparator: \.isNewline).joined(separator: " ") }
}

/// The icon after the text (the clear-filters "×").
private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

struct MessageDetail: View {
    let message: Message
    /// The student's own: nothing to star or answer.
    var sent = false
    @Environment(AppStore.self) private var store
    @State private var html: String?
    @State private var failed = false
    @Environment(\.half) private var half

    private var starred: Bool { store.data.starredMessageIDs?.contains(message.id) == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(message.title).themeFont(22, .bold, as: .title2)
                Text([sent ? "Elküldve" : message.author, message.date.hu("yMMMMd")].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.second)
                Divider()
                if failed {
                    Label(message.failedNote, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Color.pending)
                    Button("Újrapróbálás") { Task { await load() } }.font(.footnote).accentAction()
                }
                HTMLText(html: html ?? message.shownHTML)
                if !message.attachments.isEmpty {
                    AttachmentList(attachments: message.attachments).padding(.top, 8)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .themedPage()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sent {
                if message.source == "p", Outbox.school(store) != nil {
                    NavigationLink(value: MessagePage.compose(message.id)) { Label("Válasz", systemImage: "arrowshape.turn.up.left") }
                        .accessibilityIdentifier("messageReply")
                }
                Button { store.toggleMessageStar(message.id) } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                }
                .accessibilityLabel(starred ? "Csillag eltávolítása" : "Csillag hozzáadása")
                .accessibilityIdentifier("messageStar")
            }
        }
        // teacher messages arrive shortened in the list; fetch the whole text
        .task(id: message.id) {
            store.markMessageRead(message.id)
            await load()
        }
    }

    private func load() async {
        do {
            if let full = try await store.fullMessage(message.id) { html = full }
            failed = false
        } catch {
            failed = !isCancellation(error)
        }
    }
}
