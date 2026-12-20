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

/// The accent (#119): Firka green, or a colour of the student's own. Saved as "green" or "custom"; an older version's
/// preset name becomes `custom` with that colour (`AccentColor.presets`).
enum AccentMode: String {
    case original = "green", custom
}

/// A picked colour as the accent: readable as text on the screen's backgrounds, and the background's colour readable on
/// it (a picked date), in both modes (ColorTests), in the hue picked.
enum AccentColor {
    static let firkaGreen: UInt32 = 0x3A7A0C
    /// The older versions' accents (their light-mode values), kept as the custom colour.
    static let presets: [String: UInt32] = ["blue": 0x0A5FCC, "teal": 0x00727A, "purple": 0x7440CC, "pink": 0xC0185C,
                                            "orange": 0xA94A00, "red": 0xC4281C, "graphite": 0x4A4A4F]

    static func color(_ rgb: UInt32) -> Color { Color(light: readable(rgb, dark: false), dark: readable(rgb, dark: true)) }

    /// `rgb` darkened (light mode) or lightened (dark mode) in HSL, keeping its hue, only until it has 4.5:1 on every
    /// background there (plain, grouped, a list row); a readable colour stays as it is.
    static func readable(_ rgb: UInt32, dark: Bool) -> UInt32 {
        let backgrounds: [UInt32] = dark ? [0x000000, 0x1C1C1E] : [0xFFFFFF, 0xF2F2F7]
        let (h, s, start) = hsl(rgb)
        var l = start, c = rgb
        while backgrounds.contains(where: { contrast(c, $0) < 4.5 }) && (dark ? l < 1 : l > 0) {
            l = dark ? min(1, l + 0.01) : max(0, l - 0.01)
            c = fromHSL(h, s, l)
        }
        return c
    }

    /// A colour from the system picker as the RGB saved (display P3 and extended values clamped to sRGB).
    static func rgb(_ color: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in UInt32((min(1, max(0, v)) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }

    private static func channels(_ rgb: UInt32) -> [Double] { [16, 8, 0].map { Double(rgb >> $0 & 0xFF) / 255 } }

    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            let c = channels(rgb).map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func hsl(_ rgb: UInt32) -> (Double, Double, Double) {
        let c = channels(rgb), hi = c.max()!, lo = c.min()!, l = (hi + lo) / 2, d = hi - lo
        guard d > 0 else { return (0, 0, l) }
        let s = d / (1 - abs(2 * l - 1))
        let h = hi == c[0] ? (c[1] - c[2]) / d + (c[1] < c[2] ? 6 : 0) : hi == c[1] ? (c[2] - c[0]) / d + 2 : (c[0] - c[1]) / d + 4
        return (h / 6, s, l)
    }

    private static func fromHSL(_ h: Double, _ s: Double, _ l: Double) -> UInt32 {
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func channel(_ t: Double) -> UInt32 {
            let t = t < 0 ? t + 1 : t > 1 ? t - 1 : t
            let v = t < 1 / 6 ? p + (q - p) * 6 * t : t < 1 / 2 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
            return UInt32((min(1, max(0, v)) * 255).rounded())
        }
        return channel(h + 1 / 3) << 16 | channel(h) << 8 | channel(h - 1 / 3)
    }
}

extension Color {
    /// Firka green: Eredeti, and "better" in a grade's reveal whatever the accent. The values the accent always had.
    static let firkaGreen = Color(light: 0x3A7A0C, dark: 0xA7DC22)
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
    var accent: AccentMode { didSet { defaults.set(accent.rawValue, forKey: Pref.accent) } }
    /// Egyéni's colour (0xRRGGBB), kept while Eredeti is chosen; its readable shades worked out once.
    var customAccent: UInt32 {
        didSet {
            defaults.set(Int(customAccent), forKey: Pref.customAccent)
            customColor = AccentColor.color(customAccent)
        }
    }
    private(set) var customColor: Color
    var home: HomeLayout { didSet { defaults.set(home.encoded(), forKey: Pref.homeLayout) } }
    /// Home: the lessons over fold into one row (Package 2).
    var collapseFinished: Bool { didSet { defaults.set(collapseFinished, forKey: Pref.homeCollapseFinished) } }
    /// #129 An older version's Adatvédelem choices (the section is gone), kept only where they hid something (never shown again unasked), with
    /// no switch any more; `resetAll` ends them. A new installation never has them.
    private(set) var hideWidgetSubject: Bool
    private(set) var hideWidgetRoom: Bool
    private(set) var hideLiveDetails: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func flag(_ key: String, _ standard: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? standard }
        appearance = defaults.string(forKey: Pref.appearance).flatMap(AppearanceChoice.init) ?? .system
        let saved = defaults.string(forKey: Pref.accent), preset = saved.flatMap { AccentColor.presets[$0] }
        accent = preset != nil ? .custom : saved.flatMap(AccentMode.init) ?? .original
        let custom = preset ?? (defaults.object(forKey: Pref.customAccent) as? Int).map { UInt32($0 & 0xFFFFFF) } ?? AccentColor.firkaGreen
        customAccent = custom
        customColor = AccentColor.color(custom)
        if let preset {  // an older version's preset, saved in the new form
            defaults.set(AccentMode.custom.rawValue, forKey: Pref.accent)
            defaults.set(Int(preset), forKey: Pref.customAccent)
        }
        home = HomeLayout.decode(defaults.data(forKey: Pref.homeLayout))
        collapseFinished = flag(Pref.homeCollapseFinished, true)
        hideWidgetSubject = flag(Pref.privacyWidgetSubject, false)
        hideWidgetRoom = flag(Pref.privacyWidgetRoom, false)
        hideLiveDetails = flag(Pref.privacyLive, false)
    }

    #if DEBUG
    /// UI tests: an older version's hides, saved as it saved them.
    func legacyHides(_ hides: [String]) {
        (hideWidgetSubject, hideWidgetRoom, hideLiveDetails) = (hides.contains("subject"), hides.contains("room"), hides.contains("live"))
        for (key, on) in [(Pref.privacyWidgetSubject, hideWidgetSubject), (Pref.privacyWidgetRoom, hideWidgetRoom), (Pref.privacyLive, hideLiveDetails)]
        where on { defaults.set(true, forKey: key) }
    }
    #endif

    // MARK: Resets: these settings only; logins, data, renames, hidden lessons, rounding, notifications stay

    func resetAppearance() { (appearance, accent, customAccent) = (.system, .original, AccentColor.firkaGreen) }
    func resetHome() { home = .standard }
    /// The reset's confirmation; with an older version's hides (#129), what they will show again, only those (#131).
    var resetMessage: String {
        let widget = [hideWidgetSubject ? "a tantárgy" : nil, hideWidgetRoom ? "a terem" : nil].compactMap { $0 }
        return ["A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak.",
                widget.isEmpty ? nil : "A widgeteken újra látszik \(widget.joined(separator: " és ")).",
                hideLiveDetails ? "Az Élő tevékenységben újra látszanak az óra részletei." : nil].compactMap { $0 }.joined(separator: " ")
    }
    func resetAll() {
        resetAppearance(); resetHome(); collapseFinished = true
        (hideWidgetSubject, hideWidgetRoom, hideLiveDetails) = (false, false, false)
        for key in [Pref.privacyWidgetSubject, Pref.privacyWidgetRoom, Pref.privacyLive] { defaults.removeObject(forKey: key) }
    }
}

extension Color {
    /// The accent the user picked.
    static var accent: Color { Personalization.shared.accent == .custom ? Personalization.shared.customColor : .firkaGreen }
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
