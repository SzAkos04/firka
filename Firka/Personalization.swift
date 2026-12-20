import Observation
import SwiftUI

// Egyebek › Beállítások › Személyre szabás: how Firka looks and what Home shows, device-wide. Every default is the app
// as it was before these settings existed.

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Rendszer"
        case .light: "Világos"
        case .dark: "Sötét"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The app's accent. Each colour reads as text on the screen's background and carries the background's colour as text on
/// it (a picked date), in both modes (ColorTests).
enum AccentChoice: String, CaseIterable, Identifiable {
    case green, blue, teal, purple, pink, orange, red, graphite
    var id: String { rawValue }
    var title: String {
        switch self {
        case .green: "Firka zöld"
        case .blue: "Kék"
        case .teal: "Türkiz"
        case .purple: "Lila"
        case .pink: "Rózsaszín"
        case .orange: "Narancssárga"
        case .red: "Piros"
        case .graphite: "Grafit"
        }
    }
    /// Light / dark mode. Green has the values the app's accent always had (the AccentColor asset is now the neutral
    /// label colour: see `accentAction`).
    var hex: (light: UInt32, dark: UInt32) {
        switch self {
        case .green: (0x3A7A0C, 0xA7DC22)
        case .blue: (0x0A5FCC, 0x5AA9FF)
        case .teal: (0x00727A, 0x3CCFD6)
        case .purple: (0x7440CC, 0xBF9BFF)
        case .pink: (0xC0185C, 0xFF8BC1)
        case .orange: (0xA94A00, 0xFFA040)
        case .red: (0xC4281C, 0xFF6B60)
        case .graphite: (0x4A4A4F, 0xC7C7CC)
        }
    }
    var color: Color { Color(light: hex.light, dark: hex.dark) }
}

/// How much a list's rows breathe. Compact never squeezes below the content (rows grow with Dynamic Type) and gives way
/// at accessibility sizes; nothing is ever cut to fit.
enum Density: String, CaseIterable, Identifiable {
    case compact, normal, spacious
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: "Kompakt"
        case .normal: "Normál"
        case .spacious: "Tágas"
        }
    }
    /// Added to (compact: taken from) a row's own vertical padding.
    func rowPadding(accessibilitySize: Bool) -> CGFloat {
        switch self {
        case .compact: accessibilitySize ? 0 : -3
        case .normal: 0
        case .spacious: 5
        }
    }
    var sectionSpacing: ListSectionSpacing {
        switch self {
        case .compact: .compact
        case .normal: .default
        case .spacious: .custom(32)
        }
    }
}

/// Home's sections, by stable ids (what is saved).
enum HomeSection: String, CaseIterable, Identifiable {
    case now, surprise, today, tests, homework, grades, messages, absences
    var id: String { rawValue }
    var title: String {
        switch self {
        case .now: "Aktuális / következő óra"
        case .surprise: "Meglepetésjegyek"
        case .today: "Mai órák"
        case .tests: "Közelgő számonkérések"
        case .homework: "Házi feladatok"
        case .grades: "Legutóbbi jegyek"
        case .messages: "Legutóbbi üzenetek"
        case .absences: "Hiányzások összesítése"
        }
    }
    var symbol: String {
        switch self {
        case .now: "clock"
        case .surprise: "gift"
        case .today: "list.bullet"
        case .tests: "exclamationmark.bubble"
        case .homework: "house"
        case .grades: "star"
        case .messages: "envelope"
        case .absences: "person.badge.clock"
        }
    }
    /// The two added with this setting start hidden: Home looks as it did.
    var shownByDefault: Bool { self != .messages && self != .absences }
    /// Not in a Neptun account (no homework, announced tests or absences there).
    var kretaOnly: Bool { self == .tests || self == .homework || self == .absences }
    /// The sections that preview a list, and their preview length before this setting.
    var defaultLimit: Int? {
        switch self {
        case .tests, .homework, .grades: 5
        case .messages: 3
        default: nil
        }
    }
    static let limits = [3, 5, 10]
}

/// Home's order, which sections show, and how many items the list previews show.
struct HomeLayout: Equatable {
    var order: [HomeSection]
    var hidden: Set<HomeSection>
    var limits: [HomeSection: Int]

    static let standard = HomeLayout(order: HomeSection.allCases, hidden: Set(HomeSection.allCases.filter { !$0.shownByDefault }), limits: [:])

    func limit(_ s: HomeSection) -> Int { limits[s] ?? s.defaultLimit ?? 5 }
    func shows(_ s: HomeSection) -> Bool { !hidden.contains(s) }
    /// What Home shows, in order: KRÉTA-only sections never in a Neptun account.
    func visible(university: Bool) -> [HomeSection] { order.filter { shows($0) && !(university && $0.kretaOnly) } }
    /// The sections to arrange, in order: all of them, less the KRÉTA-only ones in a Neptun account.
    func listed(university: Bool) -> [HomeSection] { order.filter { !(university && $0.kretaOnly) } }

    /// `s` to place `index` of the listed sections (clamped). Unlisted ones keep their places in the full order.
    mutating func move(_ s: HomeSection, to index: Int, university: Bool) {
        let listed = listed(university: university)
        guard let from = listed.firstIndex(of: s) else { return }
        var moved = listed
        moved.remove(at: from)
        moved.insert(s, at: min(max(index, 0), moved.count))
        for (i, slot) in order.indices.filter({ listed.contains(order[$0]) }).enumerated() { order[slot] = moved[i] }
    }

    private struct Saved: Codable { var order: [String]?; var hidden: [String]?; var limits: [String: Int]? }

    func encoded() -> Data? {
        try? JSONEncoder().encode(Saved(order: order.map(\.rawValue), hidden: hidden.map(\.rawValue).sorted(),
                                        limits: Dictionary(uniqueKeysWithValues: limits.map { ($0.key.rawValue, $0.value) })))
    }

    /// What was saved, made safe: unknown ids are dropped, a repeated one counts once, an invalid limit is the default.
    /// A section the save doesn't know yet (added by a later version) goes to its default place, with its default
    /// visibility. Nothing usable saved: the standard layout.
    static func decode(_ data: Data?) -> HomeLayout {
        guard let data, let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return .standard }
        var order: [HomeSection] = []
        for id in saved.order ?? [] { if let s = HomeSection(rawValue: id), !order.contains(s) { order.append(s) } }
        var hidden = Set((saved.hidden ?? []).compactMap(HomeSection.init(rawValue:)))
        for (i, s) in HomeSection.allCases.enumerated() where !order.contains(s) {
            // after the nearest section that comes before it by default, else first
            let before = HomeSection.allCases[..<i].last { order.contains($0) }
            order.insert(s, at: before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
            if !s.shownByDefault { hidden.insert(s) }
        }
        var limits: [HomeSection: Int] = [:]
        for (id, n) in saved.limits ?? [:] {
            if let s = HomeSection(rawValue: id), s.defaultLimit != nil, HomeSection.limits.contains(n) { limits[s] = n }
        }
        return HomeLayout(order: order, hidden: hidden, limits: limits)
    }
}

/// Dragging a row in a list of rows `heights` tall, by its handle: only the vertical distance counts.
enum Reorder {
    /// Where row `from`, dragged `dy` points, lands: a neighbour's place once its leading edge passes that row's middle.
    static func destination(from: Int, dy: CGFloat, heights: [CGFloat]) -> Int {
        // #111 every row measured (a real, positive height) before anything moves: an unmeasured 0 would send it to an end
        guard heights.indices.contains(from), heights.allSatisfy({ $0.isFinite && $0 > 0 }) else { return from }
        var mids: [CGFloat] = [], y: CGFloat = 0
        for h in heights { mids.append(y + h / 2); y += h }
        let half = heights[from] / 2, mid = mids[from] + dy
        if dy > 0 { return from + mids[(from + 1)...].filter { $0 < mid + half }.count }
        return from - mids[..<from].filter { $0 > mid - half }.count
    }

    /// How far row `i` is drawn from its place meanwhile: the dragged one follows the finger, the passed ones make room.
    static func offset(of i: Int, from: Int, to: Int, dy: CGFloat, heights: [CGFloat]) -> CGFloat {
        guard heights.indices.contains(from) else { return 0 }
        if i == from { return dy }
        if from < i, i <= to { return -heights[from] }
        if to <= i, i < from { return heights[from] }
        return 0
    }
}

/// The settings themselves, saved in UserDefaults as they change; every screen updates at once (Observation).
@Observable
final class Personalization {
    // changed from the UI (main thread); background work (the widget file, the Live Activity) only reads it
    nonisolated(unsafe) static let shared = Personalization()

    @ObservationIgnored private let defaults: UserDefaults

    var appearance: AppearanceChoice { didSet { defaults.set(appearance.rawValue, forKey: Pref.appearance) } }
    var accent: AccentChoice { didSet { defaults.set(accent.rawValue, forKey: Pref.accent) } }
    var density: Density { didSet { defaults.set(density.rawValue, forKey: Pref.density) } }
    var home: HomeLayout { didSet { defaults.set(home.encoded(), forKey: Pref.homeLayout) } }
    /// Órarend: Saturday and Sunday in the strip every week (a day with lessons is always there).
    var alwaysWeekends: Bool { didSet { defaults.set(alwaysWeekends, forKey: Pref.timetableWeekends) } }
    var showTeacher: Bool { didSet { defaults.set(showTeacher, forKey: Pref.timetableTeacher) } }
    var showRoom: Bool { didSet { defaults.set(showRoom, forKey: Pref.timetableRoom) } }
    var hideWidgetSubject: Bool { didSet { defaults.set(hideWidgetSubject, forKey: Pref.privacyWidgetSubject) } }
    var hideWidgetRoom: Bool { didSet { defaults.set(hideWidgetRoom, forKey: Pref.privacyWidgetRoom) } }
    var hideLiveDetails: Bool { didSet { defaults.set(hideLiveDetails, forKey: Pref.privacyLive) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func flag(_ key: String, _ standard: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? standard }
        appearance = defaults.string(forKey: Pref.appearance).flatMap(AppearanceChoice.init) ?? .system
        accent = defaults.string(forKey: Pref.accent).flatMap(AccentChoice.init) ?? .green
        density = defaults.string(forKey: Pref.density).flatMap(Density.init) ?? .normal
        home = HomeLayout.decode(defaults.data(forKey: Pref.homeLayout))
        alwaysWeekends = flag(Pref.timetableWeekends, false)
        showTeacher = flag(Pref.timetableTeacher, true)
        showRoom = flag(Pref.timetableRoom, true)
        hideWidgetSubject = flag(Pref.privacyWidgetSubject, false)
        hideWidgetRoom = flag(Pref.privacyWidgetRoom, false)
        hideLiveDetails = flag(Pref.privacyLive, false)
    }

    // MARK: Resets: these settings only; logins, data, renames, hidden lessons, rounding, notifications stay

    func resetAppearance() { (appearance, accent, density) = (.system, .green, .normal) }
    func resetHome() { home = .standard }
    func resetTimetable() { (alwaysWeekends, showTeacher, showRoom) = (false, true, true) }
    func resetPrivacy() { (hideWidgetSubject, hideWidgetRoom, hideLiveDetails) = (false, false, false) }
    func resetAll() { resetAppearance(); resetHome(); resetTimetable(); resetPrivacy() }
}

extension Color {
    /// The accent the user picked.
    static var accent: Color { Personalization.shared.accent.color }
}

// The accent policy: neutral by default (the AccentColor asset is the label colour), so a control whose shape already
// says it's a control (an alert's or a toolbar's button, an arrow, a bordered button) isn't coloured. The accent marks
// what carries meaning: the selected tab, switches, selected and current days and lessons, unread and starred marks,
// links, and actions that are only text (`accentAction`). Grade, absence and change colours are their own.

extension View {
    /// An action that is only text (a list row, an inline retry, a link): the accent says it can be tapped.
    func accentAction() -> some View { tint(Color.accent) }
}

/// Every switch in the accent (Personalized applies it app-wide). A Menu's content needs `.toggleStyle(.automatic)`.
struct AccentSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Color.accent)
    }
}
