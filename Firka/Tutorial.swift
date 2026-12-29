import SwiftUI
import WidgetKit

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

/// One thing worth knowing each; the look once the app is known, and the notifications last, as iOS's question about them
/// comes next. Every account has all of these features; a university's Home and notifications have less.
enum TutorialPage: CaseIterable {
    case home, surprise, hide, widgets, theme, notifications

    var title: String {
        switch self {
        case .theme: "Válassz kinézetet"
        case .home: "Kezdőlap"
        case .surprise: "Meglepetésjegyek"
        case .hide: "Elmarad egy óra?"
        case .widgets: "Widgetek"
        case .notifications: "Értesítések"
        }
    }

    func text(university: Bool) -> String {
        switch self {
        case .theme:
            "Koppints arra, amelyik tetszik. Később a Beállítások › Személyre szabás alatt bármikor lecserélheted."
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

extension TutorialPage {
    /// Beside a page's picture, and inside its ground: less on a narrow phone, so that the lesson card is as wide as on the smallest
    /// phone's Home (343 of 375 pt). In less its words don't fit beside the number.
    static func pictureEdge(screen: CGFloat) -> CGFloat { min(16, max(0, (screen - 343) / 4)) }
}

/// The pages one after the other, by the button or a swipe; `done` for "Kihagyás" and "Kezdjük" alike.
struct TutorialView: View {
    let university: Bool
    let done: () -> Void
    @State private var index = 0
    @AccessibilityFocusState private var focused: Int?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let s = theme.style, pages = TutorialPage.allCases, last = index == pages.count - 1
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: done) { Text("Kihagyás").themeFont(17, .semibold).padding(.horizontal, 20).frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accentAction()
                    .accessibilityIdentifier("tutorialSkip")
            }
            TabView(selection: $index) {
                ForEach(pages.indices, id: \.self) { i in
                    TutorialPageView(page: pages[i], university: university, shown: i == index)
                        .accessibilityFocused($focused, equals: i)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule().fill(i == index ? s.accent : s.second.opacity(0.35)).frame(width: i == index ? 24 : 8, height: 8)
                }
            }
            .padding(.vertical, 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(index + 1). oldal, összesen \(pages.count)")
            Button {
                if last { done() } else { withAnimation(still ? nil : .snappy) { index += 1 } }
            } label: {
                Text(last ? "Kezdjük" : "Tovább").themeFont(18, .bold, as: .headline, limit: 1.7)
                    .foregroundStyle(theme == .negyvenot ? Negyvenot.live : s.onHero)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(s.hero, in: RoundedRectangle(cornerRadius: theme == .kockas ? 14 : theme == .plakat ? 18 : 27, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tutorialNext")
            .frame(maxWidth: 480).padding(.horizontal, 20).padding(.bottom, 12)
        }
        .animation(still ? nil : .snappy, value: index)
        .fontDesign(s.face == .rounded ? .rounded : nil)
        .background { GroundSlot().ignoresSafeArea() }
        .onChange(of: index) { focused = index }
    }
}

/// A page's title: a long word is smaller, not broken (Meglepetésjegyek on a 375 pt phone, or with a larger text).
struct TutorialTitle: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        let s = theme.style
        Text(text).themeFont(30, s.face == .geologica ? .medium : .heavy, as: .title1, limit: 1.7).foregroundStyle(s.ink ?? .primary)
            .lineLimit(text.contains(" ") ? nil : 1).minimumScaleFactor(0.4)
    }
}

private struct TutorialPageView: View {
    let page: TutorialPage
    let university: Bool
    let shown: Bool
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let s = theme.style, large = type.isAccessibilitySize
        let words = VStack(alignment: .leading, spacing: 10) {
            TutorialTitle(text: page.title)
                .accessibilityAddTraits(.isHeader)
            Text(page.text(university: university)).foregroundStyle(.second)
        }
        .fixedSize(horizontal: false, vertical: true)  // wraps whole, never "…"
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        // on the paper's lines
        .background(s.noteGround ?? .clear)
        // scrolls when it is too much for the screen; otherwise centred
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 24) {
                    if large { words }  // the picture doesn't push them off the screen
                    if page == .theme {
                        ThemeGrid().padding(.horizontal, 24)
                    } else {
                        picture(edge: TutorialPage.pictureEdge(screen: screen.size.width), short: screen.size.height < 540)
                    }
                    if !large { words }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: 480, minHeight: screen.size.height).frame(maxWidth: .infinity)  // together on an open iPhone Duo
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .accessibilityElement(children: .contain)
    }

    /// The feature itself, drawn by the theme, on a ground of its own where the theme has colours for that.
    private func picture(edge: CGFloat, short: Bool) -> some View {
        TutorialPicture(page: page, shown: shown)
            .frame(maxWidth: 350)
            .padding(.vertical, short ? 14 : 26).padding(.horizontal, edge)  // a closed iPhone Duo's words whole under it
            .frame(maxWidth: .infinity, minHeight: short ? 0 : 330)
            .background {
                switch theme {
                case .kihegyezve: RoundedRectangle(cornerRadius: 32, style: .continuous).fill(theme.style.accent.opacity(0.12))
                case .plakat: RoundedRectangle(cornerRadius: 40, style: .continuous).fill(poster)
                case .kockas, .negyvenot, .merleg: EmptyView()
                }
            }
            .padding(.horizontal, edge)
            .dynamicTypeSize(.large)  // a picture: it doesn't grow with the text
            .environment(\.posterTop, nil)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var poster: Color {
        switch page {
        case .theme, .home: Plakat.plan
        case .surprise: Plakat.absences
        case .hide: Plakat.plan
        case .widgets: Plakat.home
        case .notifications: Plakat.more
        }
    }
}

/// What a page is about, as it looks in the app, with made-up data. `shown`: its page is, so what moves may.
private struct TutorialPicture: View {
    let page: TutorialPage
    let shown: Bool
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    /// It has happened: the grade is turned over, the lesson pulled aside, the notifications are in.
    @State private var played = false
    /// The widgets' countdown is iOS's, from the real clock; one moment for all redraws, or it would start again at each.
    @State private var opened = Date()

    var body: some View {
        Group {
            switch page {
            case .theme: EmptyView()
            case .home: home
            case .surprise: surprise
            case .hide: hide
            case .widgets: widgets
            case .notifications: notifications
            }
        }
        .task(id: shown) {
            guard shown, !played else { return }
            if !still { try? await Task.sleep(for: .milliseconds(700)) }
            guard !Task.isCancelled else { return }
            withAnimation(still ? nil : .snappy(duration: 0.5)) { played = true }
        }
        .onDisappear { played = false }  // out of sight, not while it slides away: it plays again when the page comes back
    }

    /// Rows as a list has them.
    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(spacing: 0, content: rows)
            .background { if theme.style.bare { theme.style.background } else { theme.style.card } }
            .clipShape(RoundedRectangle(cornerRadius: theme.style.bare ? 0 : 24, style: .continuous))
    }

    private func lesson(_ l: Lesson, active: Bool = false) -> some View {
        let s = theme.style
        return LessonRow(lesson: l, active: active).padding(.horizontal, s.fullRows ? 0 : 16).padding(.vertical, s.fullRows ? 0 : s.bare ? 7 : 11)
    }

    private var home: some View {
        let s = theme.style
        return VStack(spacing: s.bare ? 20 : 14) {
            NowCard(card: .init(kind: .lesson, lesson: SampleDay.current, then: SampleDay.next), now: SampleDay.now)
                .padding(.horizontal, s.fullRows || s.bare ? 0 : 18).padding(.vertical, s.fullRows ? 0 : 10)
                .background { NowGroundSlot() }.clipShape(RoundedRectangle(cornerRadius: s.bare || theme == .kockas ? 0 : 26, style: .continuous))
            card { lesson(SampleDay.next) }
        }
    }

    private var surprise: some View {
        let grade = { (id: String, subject: String, value: Int, topic: String) in
            Grade(id: id, date: SampleDay.now, recorded: SampleDay.now, subject: Subject(id: id, raw: subject), kind: .midYear, value: .grade, number: value, weight: 100, topic: topic)
        }
        let row = { (g: Grade, hidden: Bool, note: String?) in
            NewGradeRow(grade: g, hidden: hidden, note: note.map { RevealNote(text: $0, good: true) }, onReveal: {})
                .padding(.horizontal, 16).padding(.vertical, 13)
        }
        return card {
            row(grade("1", "matematika", 5, "Egyenletek"), !played, played ? "Átlag 4,25 → 4,40 ▲" : nil)
            row(grade("2", "történelem", 4, "Az Árpád-kor"), true, nil)
            row(grade("3", "angol nyelv", 5, "Szódolgozat"), true, nil)
        }
    }

    private var hide: some View {
        card {
            lesson(SampleDay.current)
            lesson(SampleDay.next)
                .background(theme.style.rows)
                .offset(x: played ? -96 : 0)
                .background(alignment: .trailing) {
                    // iOS's own button beside a row that is pulled aside
                    VStack(spacing: 4) { Image(systemName: "eye.slash"); Text("Elrejtés").font(.caption) }
                        .foregroundStyle(.white).frame(width: 96).frame(maxHeight: .infinity).background(Color(hex: 0x6E6E73))
                }
                .clipped()
            lesson(SampleDay.last)
        }
    }

    private var widgets: some View {
        let now = opened, s: Snapshot = {
            var s = Snapshot()
            s.lessons = [SampleDay.lesson(3, "Informatika", "121", -10, now: now), SampleDay.lesson(4, "Testnevelés", "128", 45, now: now), SampleDay.lesson(5, "Matematika", "135", 100, now: now)]
            (s.syncedWeeks, s.updated) = ([now.startOfWeek], now)
            return s
        }()
        let entry = WidgetEntryData(s.widgetData, at: now)
        let tile = { (family: WidgetFamily, width: CGFloat?) in
            FirkaWidgetView(entry: entry, family: family).fontDesign(.default).padding(16).frame(width: width, height: 158).frame(maxWidth: width == nil ? .infinity : nil)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
        return VStack(spacing: 16) { tile(.systemMedium, nil); tile(.systemSmall, 158) }
    }

    private var notifications: some View {
        let banner = { (title: String, text: String, order: Double) in
            HStack(spacing: 12) {
                Image("Logo").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(text).font(.subheadline).foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }
            .fontDesign(.default)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .offset(y: played || still ? 0 : -24).opacity(played || still ? 1 : 0)
            .animation(still ? nil : .snappy(duration: 0.4).delay(order * 0.18), value: played)
        }
        return VStack(spacing: 10) {
            banner("Új jegy érkezett", "Matematika: új jegy", 0)
            banner("Elmarad: Testnevelés", "Kedd, 4. óra · 10:45–11:30", 1)
            banner("Új üzenet", "Osztálykirándulás", 2)
        }
    }
}
