import Foundation
import Network
import Testing
@testable import Firka

extension Global {
    @MainActor @Suite("A real server: what iOS caches, what a message's HTML loads", .serialized)
    final class LoopbackTests {
        @Test("AUD-004 a message's HTML asks nothing of any server when it's shown")
        func htmlLoadsNothing() async throws {
            let server = try Loopback()
            defer { server.stop() }
            let h = server.address + "/"
            // the server is there and would be seen
            _ = try await URLSession.shared.data(from: URL(string: h + "control")!)
            #expect(server.paths == ["/control"])
            for html in ["<img src=\"\(h)img\">", "<div style=\"background-image:url(\(h)background)\">a</div>", "<p style=\"content:url(\(h)content)\">a</p>",
                         "<table background=\"\(h)table\"><tr><td>a</td></tr></table>", "<body background=\"\(h)body\">a</body>",
                         "<ul style=\"list-style-image:url(\(h)list)\"><li>a</li></ul>", "<input type=image src=\"\(h)input\">a",
                         "<video poster=\"\(h)poster\" src=\"\(h)video\"></video>a", "<object data=\"\(h)object\"></object>a", "<embed src=\"\(h)embed\">a",
                         "<svg><image href=\"\(h)svg\" width=1 height=1 /></svg>a", "<style>body{background:url(\(h)unclosed)}a",
                         "<frameset><frame src=\"\(h)frame\"></frameset>", "<base href=\"\(h)\"><table background=\"base\"><tr><td>a</td></tr></table>"] {
                _ = HTMLText.render(html)
            }
            try await Task.sleep(for: .milliseconds(300))
            #expect(server.paths == ["/control"], "\(server.paths.dropFirst())")
            #expect(HTMLText.render("<p>Szia, <b>világ</b> &eacute;</p>").map { String($0.characters) } == "Szia, világ é", "its own text and style stay")
        }

        @Test("AUD-007 iOS keeps no answer: another account asking the same address gets its own", arguments: ["", "Cache-Control: private, max-age=3600\r\n"])
        func nothingCached(headers: String) async throws {
            let server = try Loopback(headers: headers)
            defer { server.stop() }
            var r = URLRequest(url: URL(string: server.address + "/ellenorzo/v3/sajat/Ertekelesek")!)
            for account in ["Bearer A", "Bearer B"] {
                r.setValue(account, forHTTPHeaderField: "authorization")
                let (data, _) = try await URLSession.shared.data(for: r)
                #expect(String(decoding: data, as: UTF8.self) == account)
            }
            #expect(server.paths.count == 2)
            #expect(URLSession.shared.configuration.urlCache?.cachedResponse(for: r) == nil && URLCache.shared.cachedResponse(for: r) == nil)
        }
    }
}

/// A real web server on this machine, for what `Stub` (a URLProtocol) can't show: iOS's own cache, and what WebKit loads.
/// Every answer is the request's own Authorization, with `headers` added.
private final class Loopback: @unchecked Sendable {
    private let listener: NWListener, lock = NSLock()
    private var log: [String] = []
    /// The paths asked for, in order.
    var paths: [String] { lock.withLock { log } }
    var address: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }

    init(headers: String = "") throws {
        let local = NWParameters.tcp
        local.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: local)
        let ready = DispatchSemaphore(value: 0), queue = DispatchQueue(label: "loopback")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return c.cancel() }
            c.start(queue: queue)
            c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let lines = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: "\r\n")
                guard let path = lines[0].split(separator: " ").dropFirst().first else { return c.cancel() }
                self.lock.withLock { self.log.append(String(path)) }
                let body = lines.first { $0.lowercased().hasPrefix("authorization: ") }.map { String($0.dropFirst(15)) } ?? ""
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\(headers)Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                c.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in c.cancel() })
            }
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else { throw URLError(.cannotConnectToHost) }
    }
    func stop() { listener.cancel() }
}
