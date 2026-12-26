import SwiftUI
import WebKit

/// Choosing a university: the checked list (searchable), or a typed Neptun address. Then its own login page.
struct UniversityPicker: View {
    /// From the expired login's page: see AppStore.signedIn(neptun:renewing:).
    var renewing = false
    let done: () -> Void
    @State private var search = ""
    @State private var checking = false
    @State private var error: String?
    @State private var typing = false
    @State private var address = ""
    @State private var chosen: Institution?

    var body: some View {
        NavigationStack {
            ThemeList {
                Section {
                    ForEach(KnownInstitution.search(search, in: KnownInstitution.all)) { u in
                        Button(u.name) { Task { await open(u.web, name: u.name, omCode: u.omCode) } }
                            .foregroundStyle(.primary)
                    }
                } footer: { Note {
                    Text("A Neptun új webes felületét használó intézmények.")
                } }
                Section {
                    Button("Cím megadása") { typing = true }.accentAction().accessibilityIdentifier("neptunAddress")
                } header: { SectionTitle("Nincs a listán?") } footer: { Note {
                    Text("A Neptun webes címe, ahol be szoktál lépni, pl. https://neptun.egyetem.hu/hallgato/")
                } }
            }
            .keyboardOverList()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Egyetem keresése")
            .overlay { if checking { ProgressView("Ellenőrzés…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
            .disabled(checking)
            .navigationTitle("Egyetem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Mégse", action: done) } }
            .alert("Neptun címe", isPresented: $typing) {
                TextField("https://…", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Tovább") {
                    guard let url = Institution.address(address) else {
                        error = address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Add meg a Neptun webes címét." : "Ez nem érvényes webcím. Például: https://neptun.egyetem.hu/hallgato/"
                        return
                    }
                    Task { await open(url, name: url.host ?? "Egyetem", omCode: nil) }
                }
                Button("Mégse", role: .cancel) {}
            }
            .alert("Nem sikerült", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .navigationDestination(item: $chosen) { NeptunLoginPage(institution: $0, renewing: renewing, done: done) }
        }
    }

    private func open(_ web: URL, name: String, omCode: String?) async {
        checking = true
        defer { checking = false }
        do {
            chosen = try await Institution.discover(web: web, name: name, omCode: omCode)
        } catch NeptunError.notNeptun {
            error = "Ezen a címen nem található a Neptun új webes felülete."
        } catch {
            self.error = "A Neptun nem érhető el. Próbáld újra később."
        }
    }
}

/// The university's own Neptun login page; captcha and the authenticator code are typed there, never in Firka.
struct NeptunLoginPage: View {
    let institution: Institution
    var renewing = false
    let done: () -> Void
    @Environment(AppStore.self) private var store
    @State private var signingIn = false
    @State private var saveFailed = false
    @State private var loadFailed = false
    @State private var attempt = 0  // a new web view for "Újrapróbálás"

    var body: some View {
        NeptunLoginWebView(institution: institution, onFailed: { _ in loadFailed = true }) { session in
            guard !signingIn else { return }
            signingIn = true
            Task {
                guard await store.signedIn(neptun: session, renewing: renewing) else { signingIn = false; saveFailed = true; return }
                await store.afterLogin()
                done()
            }
        }
        .overlay { if signingIn { ProgressView("Bejelentkezés…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
        .id(attempt)
        .alert(AppStore.notSaved, isPresented: $saveFailed) { Button("Bezárás", action: done) }
        .alert("Nem sikerült betölteni a Neptun bejelentkezési oldalát.", isPresented: $loadFailed) {
            Button("Újrapróbálás") { attempt += 1 }
            Button("Bezárás", role: .cancel, action: done)
        }
        .navigationTitle(institution.web.host ?? institution.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Watches the page until it holds a logged-in session (BME's client keeps `access_token` in sessionStorage),
/// then hands over that token and the university's cookies (NeptunLogin.session).
struct NeptunLoginWebView: UIViewRepresentable {
    let institution: Institution
    let onFailed: (Error) -> Void
    let onSession: (NeptunSession) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(institution: institution, onSession: onSession, onFailed: onFailed) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()  // always a clean login
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: institution.web))
        context.coordinator.watch(web)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        let institution: Institution
        let onSession: (NeptunSession) -> Void
        let onFailed: (Error) -> Void
        private var timer: Timer?
        private var handed = false

        init(institution: Institution, onSession: @escaping (NeptunSession) -> Void, onFailed: @escaping (Error) -> Void = { _ in }) {
            self.institution = institution
            self.onSession = onSession
            self.onFailed = onFailed
        }

        /// The Angular app logs in without a page load, so look every second too.
        func watch(_ web: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak web] _ in
                Task { @MainActor in if let web { self?.check(web) } }
            }
        }

        /// The page is closed (or done): a read still on its way hands nothing over.
        func stop() {
            handed = true
            timer?.invalidate()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { check(webView) }
        // offline, DNS, TLS: said, with a retry, instead of watching a page that never comes
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

        private func failed(_ error: Error) {
            guard !handed, LoginWebView.isLoadFailure(error) else { return }
            log.error("Neptun login page: \(logSummary(error), privacy: .public)")
            onFailed(error)
        }

        private func check(_ web: WKWebView) {
            guard !handed, NeptunLogin.canRead(web.url, institution: institution) else { return }
            web.evaluateJavaScript(NeptunLogin.script) { [weak self] result, _ in
                guard let self, let text = result as? String,
                      let storage = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8)),
                      storage["access_token"]?.isEmpty == false else { return }
                web.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    Task { @MainActor in self.deliver(storage: storage, cookies: cookies) }
                }
            }
        }

        /// Once, and only while the page is open: a read still running when it was closed hands nothing over.
        func deliver(storage: [String: String], cookies: [HTTPCookie]) {
            guard !handed, let s = NeptunLogin.session(storage: storage, cookies: cookies, institution: institution) else { return }
            stop()
            onSession(s)
        }
    }
}
