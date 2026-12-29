import Observation
import SwiftUI

// Egyebek › Beállítások › Személyre szabás: how Firka looks and what Home shows, device-wide.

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
        // every row measured (a real, positive height) before anything moves: an unmeasured 0 would send it to an end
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
    // read and changed from the UI (main thread) only
    nonisolated(unsafe) static let shared = Personalization()

    @ObservationIgnored private let defaults: UserDefaults

    var appearance: AppearanceChoice { didSet { defaults.set(appearance.rawValue, forKey: Pref.appearance) } }
    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Pref.theme) } }
    var home: HomeLayout { didSet { defaults.set(home.encoded(), forKey: Pref.homeLayout) } }
    /// Home: the lessons over fold into one row.
    var collapseFinished: Bool { didSet { defaults.set(collapseFinished, forKey: Pref.homeCollapseFinished) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Pref.appearance).flatMap(AppearanceChoice.init) ?? .system
        theme = defaults.string(forKey: Pref.theme).flatMap(AppTheme.init) ?? .kihegyezve
        home = HomeLayout.decode(defaults.data(forKey: Pref.homeLayout))
        collapseFinished = defaults.object(forKey: Pref.homeCollapseFinished) as? Bool ?? true
        for old in ["accentColor", "customAccent"] { defaults.removeObject(forKey: old) }  // the accent of versions before the themes
    }

    // MARK: Resets: these settings only; logins, data, renames, hidden lessons, rounding, notifications stay

    func resetAppearance() { (appearance, theme) = (.system, .kihegyezve) }
    func resetHome() { home = .standard }
    func resetAll() {
        resetAppearance(); resetHome(); collapseFinished = true
    }
}

extension Color {
    /// The chosen theme's accent.
    static var accent: Color { Personalization.shared.theme.style.accent }
}

// The accent policy: neutral by default (the AccentColor asset is the label colour), so a control whose shape already
// says it's a control (an alert's or a toolbar's button, an arrow, a bordered button) isn't coloured. The accent marks
// what carries meaning: the selected tab, switches, selected and current days and lessons, unread and starred marks,
// links, and actions that are only text (`accentAction`). Grade, absence and change colours are their own.

extension View {
    /// An action that is only text (a list row, an inline retry, a link): the accent says it can be tapped.
    func accentAction() -> some View { tint(Color.accent).underline(Personalization.shared.theme.style.ruled) }  // black on white, a line says it
}

/// Every switch in the accent (Personalized applies it app-wide). A Menu's content needs `.toggleStyle(.automatic)`.
struct AccentSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Personalization.shared.theme.style.toggle ?? .accent)
    }
}
