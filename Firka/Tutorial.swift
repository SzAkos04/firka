import SwiftUI

// The first-use tutorial: after the first login on this installation, and again from Beállítások.

/// Who gets it. `Pref.tutorial`: unset until it came up, false while it is still due, true once closed.
enum Tutorial {
    /// UI tests: FIRKA_TUTORIAL=1 shows it in demo mode, as after a first login.
    static var forced: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FIRKA_TUTORIAL"] == "1"
        #else
        false
        #endif
    }

    /// At launch: whoever is signed in already (the update that brought the tutorial), or was before, isn't shown it.
    static func atLaunch(loggedIn: Bool, forced: Bool = Tutorial.forced, _ defaults: UserDefaults = .standard) {
        if forced {
            defaults.removeObject(forKey: Pref.tutorial)
        } else if defaults.object(forKey: Pref.tutorial) == nil, loggedIn || defaults.object(forKey: Pref.account) != nil {
            finish(defaults)
        }
    }

    /// Whether it comes before the tabs of a signed-in account.
    static func due(seen: Bool, demo: Bool, forced: Bool = Tutorial.forced) -> Bool { !seen && (!demo || forced) }

    static func finish(_ defaults: UserDefaults = .standard) { defaults.set(true, forKey: Pref.tutorial) }
}

/// One thing worth knowing each. Every account has all of these features; a university's Home and notifications have less.
enum TutorialPage: CaseIterable {
    case home, surprise, hide, widgets, notifications

    var symbol: String {
        switch self {
        case .home: "house"
        case .surprise: "gift"
        case .hide: "eye.slash"
        case .widgets: "apps.iphone"
        case .notifications: "bell.badge"
        }
    }

    var title: String {
        switch self {
        case .home: "Kezdőlap"
        case .surprise: "Meglepetésjegyek"
        case .hide: "Elmarad egy óra?"
        case .widgets: "Widgetek"
        case .notifications: "Értesítések"
        }
    }

    func text(university: Bool) -> String {
        switch self {
        case .home:
            "Itt látod a mostani vagy következő órádat, a mai órákat, \(university ? "" : "a számonkéréseket, a házi feladatokat ")és a friss jegyeket. A sorrendet a Személyre szabásban változtathatod meg."
        case .surprise:
            "Alapból az új jegy kérdőjel mögött vár, amíg rá nem koppintasz, és addig az átlagban sem látszik. A Beállításokban kikapcsolhatod."
        case .hide:
            "Ha egy órát nem tartanak meg, az Órarendben húzd balra, és rejtsd el. Csak a Firkában tűnik el: az órarendből, a kezdőlapról, a widgetből és az értesítésekből."
        case .widgets:
            "Tedd ki a Firka widgetjét a kezdőképernyőre vagy a zárolt képernyőre. Megnyitás nélkül látod a mostani és a következő órádat."
        case .notifications:
            "Ha engedélyezed, a Firka értesíthet \(university ? "az új jegyekről, az órarend változásairól és az üzenetekről" : "az új jegyekről, az órarend változásairól, a házi feladatokról, a számonkérésekről, a hiányzásokról és az üzenetekről"). A Beállításokban választhatod ki, miről szóljon."
        }
    }
}

/// The pages one after the other; `done` for "Kihagyás" and "Kezdjük" alike.
struct TutorialView: View {
    let university: Bool
    let done: () -> Void
    @State private var index = 0
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        let page = TutorialPage.allCases[index], last = index == TutorialPage.allCases.count - 1
        NavigationStack {
            VStack(spacing: 0) {
                // scrolls at accessibility sizes, above the button; otherwise centred
                GeometryReader { screen in
                    ScrollView {
                        VStack(spacing: 20) {
                            Image(systemName: page.symbol)
                                .font(.system(size: 72))
                                .foregroundStyle(Color.accent)
                                .accessibilityHidden(true)
                            Text(page.title)
                                .font(.title.bold())
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityFocused($titleFocused)
                            Text(page.text(university: university))
                                .foregroundStyle(.secondary)
                            Text("\(index + 1) / \(TutorialPage.allCases.count)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)  // wraps whole, never "…"
                        .padding(24)
                        .frame(maxWidth: .infinity, minHeight: screen.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(index)  // every page starts at its top
                }
                Button {
                    if last { done() } else { index += 1 }
                } label: {
                    Text(last ? "Kezdjük" : "Tovább").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(Color(.systemBackground))  // the accent is made to read against it, in both modes
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accent)
                .accessibilityIdentifier("tutorialNext")
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Kihagyás", action: done).accentAction().accessibilityIdentifier("tutorialSkip")
                }
            }
            .onChange(of: index) { titleFocused = true }
        }
    }
}
