import SwiftUI
import WebKit

struct LoginScreen: View {
    var reauth = false
    /// Another account besides the active one: a sheet over Egyebek.
    var adding = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showWeb = false
    @State private var showUniversity = false
    @State private var error: String?
    @State private var confirmLogout = false

    var body: some View {
        // scrolls when the text is too big for one screen (accessibility sizes); otherwise fills it as before
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 20) {
                    Spacer()
                    Image("Logo")
                        .resizable()
                        .frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                    Text("Firka").font(.largeTitle.bold())
                    if several {
                        VStack {
                            Text(store.label.title).font(.headline)
                            if let s = store.label.detail { Text(s).font(.footnote).foregroundStyle(.second) }
                        }
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("expiredAccount")
                    }
                    Text(reauth ? "A bejelentkezésed lejárt. Jelentkezz be újra."
                         : adding ? "Jelentkezz be a másik fiókkal. A mostani fiókod és az adatai megmaradnak."
                         : "Nem hivatalos KRÉTA- és Neptun-kliens. Jelentkezz be az iskolád KRÉTA-fiókjával vagy az egyetemed Neptun-fiókjával.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.second)
                        .fixedSize(horizontal: false, vertical: true)  // wraps whole, never "…"
                        .padding(.horizontal)
                    if let error {
                        Text(error).foregroundStyle(Color.unjustified).font(.footnote).multilineTextAlignment(.center)
                    }
                    Spacer()
                    // the system whose login expired stands out
                    let neptun = reauth && store.data.university
                    system("KRÉTA (iskola)", main: !neptun) { showWeb = true }.accessibilityIdentifier("loginKreta")
                    system("Neptun (egyetem)", main: neptun) { showUniversity = true }.accessibilityIdentifier("loginNeptun")
                    if several {
                        Menu("Váltás másik fiókra") {
                            ForEach(store.parked) { account in
                                Button(account.label.full) { if !store.switchAccount(to: account.id) { error = store.error } }
                            }
                        }
                        .accentAction()
                        .accessibilityIdentifier("switchAccount")
                    }
                    if reauth {
                        Button("Később") { store.postponeLogin() }.accentAction().accessibilityIdentifier("loginLater")
                        Button(role: .destructive) { confirmLogout = true } label: { DestructiveLabel("Kijelentkezés") }
                    }
                    #if DEBUG
                    if !reauth && !adding { Button("Demó mód (tesztadatok)") { store.startDemo() }.font(.footnote).accentAction() }
                    #endif
                }
                .padding(24)
                .frame(maxWidth: 480, minHeight: screen.size.height).frame(maxWidth: .infinity)  // no buttons across an open iPhone Duo
            }
            .scrollBounceBehavior(.basedOnSize)
            .background { GroundSlot().ignoresSafeArea() }
            .modifier(BarCover())
        }
        .confirmsLogout($confirmLogout, of: several ? store.label : nil, next: store.parked.first?.label) {
            if store.logout() { store.needsReauth = false } else { error = store.error }  // the login is still there: said
        }
        .sheet(isPresented: $showUniversity) { UniversityPicker(renewing: reauth) { showUniversity = false } }
        .sheet(isPresented: $showWeb) {
            LoginSheet(prefill: reauth ? LoginPrefill(store.signedInAs, school: store.data.schoolName) : nil) { result in
                showWeb = false
                switch result {
                case .success(let signedIn): if signedIn, adding { dismiss() }  // it was the active account: nothing else closes this
                case .failure(let e): error = e.localizedDescription
                }
            }
        }
        .environment(\.posterTop, PosterTop())  // Egyebek's coloured field stays there, off the sheets too
    }

    @ViewBuilder private func system(_ name: String, main: Bool, action: @escaping () -> Void) -> some View {
        let label = Text(name).font(.headline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.vertical, 6)
        if main {
            Button(action: action) { label.foregroundStyle(.white) }.buttonStyle(.borderedProminent).tint(.callToAction)
        } else {
            Button(action: action) { label }.buttonStyle(.bordered)
        }
    }

    /// The expired login's page says whose it is only when there is another one.
    private var several: Bool { reauth && !store.parked.isEmpty }
}

/// What Firka knows of an expired login, for KRÉTA's own login page: its user name and school. Never the password: Firka
/// doesn't have it. The page's fields were read off it in December 2026, not tried with a real account; should they have
/// changed, the page stays as it came.
struct LoginPrefill: Equatable {
    var user: String
    var code: String
    /// The school's name as the page shows it.
    var school: String

    init?(_ login: Login?, school: String?) {
        guard case .kreta(let t)? = login, let school = school?.nilIfEmpty else { return nil }
        (user, code, self.school) = (t.username, t.iss, school)
    }

    static func canFill(_ url: URL?) -> Bool { url?.scheme == "https" && url?.host == "idp.e-kreta.hu" && (url?.port ?? 443) == 443 }

    /// All of it or nothing, and nothing over what is there already. The address is checked in the page too: it may have moved
    /// on since `canFill`.
    static let script = """
        if (location.origin !== 'https://idp.e-kreta.hu') return false;
        const fields = [['UserName', user], ['instituteSelector', school], ['InstituteCode', code]]
            .map(([id, value]) => [document.getElementById(id), value]);
        if (!fields.every(([field]) => field && 'value' in field && field.type !== 'password' && !field.value)) return false;
        for (const [field, value] of fields) field.value = value;
        return true;
        """

    /// The values go as arguments, never as the script's text; in a world of its own, which the page's scripts don't see.
    @MainActor func fill(_ web: WKWebView) {
        guard Self.canFill(web.url) else { return }
        web.callAsyncJavaScript(Self.script, arguments: ["user": user, "code": code, "school": school], in: nil, in: .defaultClient)
    }
}

struct LoginPageError: LocalizedError {
    var errorDescription: String? { "Nem sikerült betölteni a KRÉTA bejelentkezési oldalát. Próbáld újra." }
}

/// KRÉTA's own login page in a web view; we catch the OAuth redirect and swap the code for tokens.
struct LoginSheet: View {
    var prefill: LoginPrefill?
    /// Whether it ended with a login (not "Mégse"), or what went wrong.
    let done: (Result<Bool, Error>) -> Void
    @Environment(AppStore.self) private var store
    @State private var pkce = PKCE()
    @State private var loginTask: Task<Void, Never>?
    @State private var exchanging = false
    @State private var pageLoaded = false

    var body: some View {
        NavigationStack {
            LoginWebView(url: pkce.loginURL, state: pkce.state, prefill: prefill, onLoaded: { pageLoaded = true },
                         onFailed: { e in done(.failure(e is LoginRefused ? e : LoginPageError())) }) { code in
                exchanging = true
                loginTask = Task {
                    do {
                        try await store.login(code: code, pkce: pkce)
                        done(.success(true))
                    } catch {
                        log.error("login failed: \(logSummary(error), privacy: .public)")
                        if !Task.isCancelled { done(.failure(error)) }
                    }
                }
            }
            .onDisappear { loginTask?.cancel() }
            .overlay { if !pageLoaded { ProgressView() } }
            .overlay { if exchanging { ProgressView("Bejelentkezés…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
            .navigationTitle("idp.e-kreta.hu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Mégse") { loginTask?.cancel(); done(.success(false)) } } }
        }
    }
}

struct LoginWebView: UIViewRepresentable {
    let url: URL
    let state: String  // the login's own: a redirect carrying another one isn't ours
    let prefill: LoginPrefill?
    let onLoaded: () -> Void
    let onFailed: (Error) -> Void
    let onCode: (String) -> Void

    /// A failure worth showing: not a navigation we cancelled, nor the redirect we stop ourselves (WebKit 102).
    nonisolated static func isLoadFailure(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return false }
        return !(e.domain == "WebKitErrorDomain" && e.code == 102)
    }

    func makeCoordinator() -> Coordinator { Coordinator(state: state, prefill: prefill, onLoaded: onLoaded, onFailed: onFailed, onCode: onCode) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()  // always a clean login, like firka
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let state: String
        let prefill: LoginPrefill?
        let onLoaded: () -> Void
        let onFailed: (Error) -> Void
        let onCode: (String) -> Void
        private var handled = false
        init(state: String, prefill: LoginPrefill? = nil, onLoaded: @escaping () -> Void, onFailed: @escaping (Error) -> Void, onCode: @escaping (String) -> Void) {
            self.state = state; self.prefill = prefill; self.onLoaded = onLoaded; self.onFailed = onFailed; self.onCode = onCode
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            prefill?.fill(webView)
            onLoaded()
        }

        // offline, DNS, TLS: without these the spinner would turn forever
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

        private func failed(_ error: Error) {
            guard !handled, LoginWebView.isLoadFailure(error) else { return }
            log.error("login page: \(logSummary(error), privacy: .public)")
            onFailed(error)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, let outcome = Kreta.redirectOutcome(url, state: state) else { return decisionHandler(.allow) }
            decisionHandler(.cancel)
            guard !handled else { return }
            handled = true
            switch outcome {
            case .success(let code): onCode(code)
            case .failure(let error): onFailed(error)  // refused or broken: said, not left on a blank page
            }
        }
    }
}
