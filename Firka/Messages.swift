import Foundation

// The messages' rules (Messages screen, Egyebek's badge, notifications).

extension Message {
    /// A sync's messages, source by source: a source that failed (nil) keeps its old messages, and a source
    /// counts as loaded once it has loaded (Notifier.changes takes its first list as a baseline).
    static func merge(_ fresh: [String: [Message]?], old: Snapshot?) -> (messages: [Message], sources: Set<String>) {
        var out: [Message] = [], sources = Set<String>()
        for (source, list) in fresh {
            if let list {
                out += list
                sources.insert(source)
            } else {
                out += (old?.messageList ?? []).filter { $0.source == source }
                if old?.messageSources.contains(source) == true { sources.insert(source) }
            }
        }
        return (out.sorted { $0.date > $1.date }, sources)
    }

    /// Its day for a list: this year's without the year.
    func shortDate(now: Date) -> String { date.hu(Calendar.hu.isDate(date, equalTo: now, toGranularity: .year) ? "MMMd" : "yMMMd") }
}

extension Snapshot {
    /// The messages to show: full texts where downloaded (that counts as read; the school system isn't told),
    /// senders as the user renamed them, titles without invisible hyphens.
    var messages: [Message] {
        messageList.map { m in
            var m = m
            if let body = messageBodies?[m.id] { m.html = body; m.unread = false }
            if readMessageIDs?.contains(m.id) == true { m.unread = false }
            m.title = m.title.replacingOccurrences(of: String.softHyphen, with: "")
            m.author = [m.author?.renamedTeacher, m.authorRole].compactMap { $0 }.joined(separator: ", ").nilIfEmpty
            return m
        }
    }

    /// Unread messages as the mailbox shows them (opened here or full text downloaded counts as read), whatever its
    /// filters; Neptun's: of the page downloaded. The mailbox line and the menu badge both count this.
    var unreadCount: Int { messages.count(where: \.unread) }
}

/// The messages screen's read state filter.
enum MessageReadFilter: String, CaseIterable {
    case all = "Összes üzenet", unread = "Olvasatlanok", read = "Olvasottak"

    func includes(_ message: Message) -> Bool {
        switch self {
        case .all: true
        case .unread: message.unread
        case .read: !message.unread
        }
    }
}

/// The messages screen's filter: which source, and a search.
enum MessageFilter: String, CaseIterable {
    case all = "Mind", inbox = "Üzenetek", notices = "Faliújság", notes = "Feljegyzések"

    /// The sources to pick from, by the account (not by what loaded): none for a university's single mailbox.
    static func choices(university: Bool) -> [MessageFilter] { university ? [] : allCases }

    /// The message id's first letter of this source (Message.source); nil: all of them.
    var source: String? { switch self { case .all: nil; case .inbox: "p"; case .notices: "n"; case .notes: "f" } }

    /// The account's sources that never loaded (Snapshot.messageSources), named as the picker names them.
    static func unloaded(_ loaded: Set<String>, university: Bool) -> [String] {
        university ? (loaded.contains("m") ? [] : [inbox.rawValue])
                   : [inbox, notices, notes].filter { !loaded.contains($0.source!) }.map(\.rawValue)
    }
    /// The account's sources that loaded before but failed in the last sync (Snapshot.failed): shown from before.
    static func stale(_ failed: Set<String>, loaded: Set<String>, university: Bool) -> [String] {
        let sources: [(String, String)] = university ? [("m", inbox.rawValue)] : [inbox, notices, notes].map { ($0.source!, $0.rawValue) }
        return sources.filter { loaded.contains($0.0) && failed.contains("messages." + $0.0) }.map(\.1)
    }
    /// The note over messages from before: which sources, or none by name when the whole sync failed.
    static func staleNote(_ stale: [String], syncFailed: Bool) -> String? {
        if syncFailed { return ListState.staleNote(failed: true, isEmpty: false, what: "üzenetek") }
        return stale.isEmpty ? nil : "Nem sikerült frissíteni: \(stale.joined(separator: ", ")). A korábban letöltött üzenetek láthatók."
    }
    static func menuTitle(university: Bool) -> String { university ? "Üzenetek" : "Üzenetek, feljegyzések" }
    /// Empty mailbox, empty search and empty source are told apart; "none starred / unread" only when the whole
    /// mailbox has none, otherwise it's the filters' "no match".
    /// - narrowed: a filter besides the source is on (read state, starred, sender).
    /// - loaded: any source ever loaded; none: nothing is known about the mailbox.
    /// - sourceLoaded: the picked one did (or none is picked).
    static func emptyTitle(anyMessages: Bool, search: String, starredOnly: Bool = false, anyStarred: Bool = true,
                           unreadOnly: Bool = false, anyUnread: Bool = true, narrowed: Bool = false, loaded: Bool = true, sourceLoaded: Bool = true) -> String {
        if !sourceLoaded { return "Nem sikerült betölteni" }
        if !anyMessages { return loaded ? "Nincs üzenet" : "Nem sikerült betölteni az üzeneteket" }
        if !search.trimmingCharacters(in: .whitespaces).isEmpty { return "Nincs találat" }
        if starredOnly && !anyStarred { return "Nincs csillagozott üzenet" }
        if unreadOnly && !anyUnread { return "Nincs olvasatlan üzenet" }
        return narrowed ? "Nincs találat" : "Ebben a kategóriában nincs üzenet"
    }

    /// The menu badge's spoken label; nil at zero, when there's no badge.
    static func unreadLabel(_ count: Int) -> String? { count == 0 ? nil : "\(count) olvasatlan üzenet" }
    static func unreadLine(_ count: Int) -> String { count == 0 ? "Mind elolvasva" : "\(count) olvasatlan" }

    /// The filters on besides the source (sender as shown, renames included), above the list; nil: none.
    static func summary(read: MessageReadFilter, starred: Bool, sender: String?) -> String? {
        let on = [read == .all ? nil : read.rawValue, starred ? "Csillagozottak" : nil, sender].compactMap { $0 }
        return on.isEmpty ? nil : on.joined(separator: " · ")
    }

    func apply(_ all: [Message], search: String) -> [Message] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return all.filter { m in
            (source == nil || m.source == source)
                && (q.isEmpty || [m.title, m.author ?? "", m.html.strippingTags].contains { $0.localizedStandardContains(q) })
        }
    }
}

extension Message {
    /// The sender picker's order: the names as shown (renamed), in Hungarian order (Cukor before Csizmadia); two
    /// shown alike by KRÉTA's name, which stays the one picked and filtered by.
    static func senderOrder(_ names: Set<String>) -> [String] {
        names.map { ($0, $0.renamedTeacher) }.sorted { a, b in
            let shown = a.1.compare(b.1, options: .caseInsensitive, locale: .hu)
            return shown == .orderedSame ? a.0.compare(b.0, locale: .hu) == .orderedAscending : shown == .orderedAscending
        }.map(\.0)
    }
}

extension String {
    /// A message typed here comes back as plain text: its lines as HTML shows them. A text with tags stays as it is.
    var lineBreaksAsHTML: String {
        range(of: "<[a-zA-Z/!]", options: .regularExpression) == nil ? replacingOccurrences(of: "\n", with: "<br>") : self
    }
}

extension Message {
    /// Its whole text didn't come: a sent message's list has none of it, the inbox's its start.
    var failedNote: String {
        html.strippingTags.isEmpty ? "Nem sikerült letölteni az üzenet szövegét." : "Nem sikerült letölteni a teljes üzenetet, csak az eleje látható."
    }
}
