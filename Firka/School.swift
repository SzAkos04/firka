import Foundation

/// A school system the app syncs with: KRÉTA (KretaProvider) or a university's Neptun (NeptunProvider). The store only talks to this.
protocol SchoolProvider: AnyObject, Sendable {
    /// Everything for the app; parts that fail keep what `old` had. Throws `KretaError.reauth` when a login is needed.
    func fetch(old: Snapshot?) async throws -> Snapshot
    /// Lessons of any week (Monday 00:00 to Sunday).
    func week(_ start: Date) async throws -> [Lesson]
    /// A message's full text, when the list gave only its start; nil when there is nothing to download.
    func fullMessage(_ id: String) async throws -> String?
    func download(_ a: Attachment) async throws -> Data
    /// Writing messages (KRÉTA only): who may be written to, the sent ones, and sending one. `send` is final: it goes out
    /// once and only while `account` is still the one logged in; `MessageError.maybeSent` when nobody knows whether it went.
    func recipients() async throws -> [Recipient]
    func sentMessages() async throws -> [Message]
    func send(_ draft: MessageDraft, from student: String, account: String?) async throws
}

extension SchoolProvider {
    func recipients() async throws -> [Recipient] { throw MessageError.unsupported }
    func sentMessages() async throws -> [Message] { throw MessageError.unsupported }
    func send(_ draft: MessageDraft, from student: String, account: String?) async throws { throw MessageError.unsupported }
}

/// A university on the new Neptun Web; `api` is found from `web` (Institution.discover).
struct Institution: Codable, Hashable {
    var name: String
    var omCode: String?
    var web: URL
    var api: URL

    /// Opens the web address (following a move), reads its public `assets/config/config.json` and takes the API
    /// address from it. Anything else than a Neptun Web there is `NeptunError.notNeptun`.
    static func discover(web: URL, name: String, omCode: String? = nil) async throws -> Institution {
        // an address copied from the browser can carry a query or a route ("#/login"): neither is part of the folder
        let typed = bare(web)
        let start = typed.absoluteString.hasSuffix("/") ? typed : typed.appendingPathComponent("")
        let (_, response) = try await URLSession.shared.data(from: start)
        guard let landed = response.url, landed.scheme == "https", (response as? HTTPURLResponse)?.statusCode == 200 else { throw NeptunError.notNeptun }
        let page = bare(landed)
        let base = page.absoluteString.hasSuffix("/") ? page : page.deletingLastPathComponent()
        let (data, resp) = try await URLSession.shared.data(from: base.appendingPathComponent("assets/config/config.json"))
        struct Config: Decodable { struct Server: Decodable { var url: String }; var apiServer: Server }
        // some write it with a byte order mark, which JSONDecoder refuses
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespacesAndNewlines))
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let config = try? JSONDecoder().decode(Config.self, from: Data(text.utf8)),
              let api = URL(string: config.apiServer.url, relativeTo: base)?.absoluteURL,
              api.scheme == "https", site(api) == site(landed) else { throw NeptunError.notNeptun }  // the token goes there
        return Institution(name: name, omCode: omCode, web: base, api: api)
    }

    private static func bare(_ u: URL) -> URL {
        var c = URLComponents(url: u, resolvingAgainstBaseURL: true)
        c?.query = nil
        c?.fragment = nil
        return c?.url ?? u
    }

    /// A typed Neptun address: trimmed, with https:// when it has no scheme; nil when it isn't a web address.
    static func address(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t.contains("://") ? t : "https://" + t), ["https", "http"].contains(u.scheme?.lowercased() ?? ""),
              let host = u.host(percentEncoded: false),
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  !label.isEmpty && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
              }) else { return nil }
        return u
    }

    /// The registrable domain, roughly: neptun.bme.hu → bme.hu.
    // last two labels: a university under a two-label public suffix (e.g. .ac.xx) would need a suffix list
    private static func site(_ u: URL) -> String? { u.host.map { $0.split(separator: ".").suffix(2).joined(separator: ".") } }
}

/// A university in the login's list (Firka/Institutions.json, made by scripts/neptun-institutions.mjs).
struct KnownInstitution: Codable, Hashable, Identifiable {
    var name: String
    var omCode: String?
    var web: URL
    var id: String { web.absoluteString }

    static let all: [KnownInstitution] = {
        guard let url = Bundle.main.url(forResource: "Institutions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([KnownInstitution].self, from: data)) ?? []
    }()

    static func search(_ text: String, in list: [KnownInstitution]) -> [KnownInstitution] {
        let q = text.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? list : list.filter { $0.name.localizedStandardContains(q) }
    }
}
