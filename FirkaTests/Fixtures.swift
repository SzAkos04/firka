import SwiftUI
import Foundation
import Testing
@testable import Firka

// Builders for realistic KRÉTA data. JSON shapes follow real responses (keys, nulls, date formats).

let subjectJSON = #"{"Uid":"1,MAT","Nev":"matematika","Kategoria":{"Uid":"1,matematika","Nev":"matematika","Leiras":"Matematika"},"SortIndex":0}"#
let historyJSON = #"{"Uid":"2,TOR","Nev":"történelem","SortIndex":1}"#

func decode<T: Decodable>(_ json: String) throws -> T {
    try Kreta.apiDecoder.decode(T.self, from: Data(json.utf8))
}

extension Collection {
    /// Its `n`th, in place of `[n]` and `first!` wherever a fault in the app could leave fewer: the test then fails. A crash would
    /// end the whole run, and put macOS's "quit unexpectedly" on the owner's screen.
    func at(_ n: Int, _ location: SourceLocation = #_sourceLocation) throws -> Element {
        try #require(dropFirst(n).first, "no [\(n)] among \(count)", sourceLocation: location)
    }
}

extension Sequence {
    /// The first `f` finds something in, each asked once. `lazy.compactMap(f).first` asks that one twice, which going down a tree of
    /// views doubles at every level: three seconds to find one deep down.
    func firstHit<T>(_ f: (Element) -> T?) -> T? {
        for e in self { if let hit = f(e) { return hit } }
        return nil
    }
}

/// A grade as KRÉTA sends it. `kind`: "evkozi_jegy_ertekeles", "felevi_jegy_ertekeles", "evvegi_jegy_ertekeles".
func gradeJSON(_ uid: String, _ value: Int?, _ weight: Int?, valueType: String = "Osztalyzat",
               kind: String = "evkozi_jegy_ertekeles", date: String = "2025-10-01T08:00:00Z",
               subject: String = subjectJSON, text: String = "Jeles(5)", short: String? = nil, teacher: String = "Kovács Anna") -> String {
    #"{"Uid":"\#(uid)","RogzitesDatuma":"\#(date)","KeszitesDatuma":"\#(date)","LattamozasDatuma":null,"Tantargy":\#(subject),"Tema":"Törtek","Tipus":{"Uid":"1,\#(kind)","Nev":"\#(kind)","Leiras":"x"},"Mod":{"Uid":"1,irasbeli","Nev":"irasbeli","Leiras":"Írásbeli röpdolgozat"},"ErtekFajta":{"Uid":"1,\#(valueType)","Nev":"\#(valueType)","Leiras":"x"},"ErtekeloTanarNeve":"\#(teacher)","Jelleg":"Ertekeles","SzamErtek":\#(value.map(String.init) ?? "0"),"SzovegesErtek":"\#(text)","SulySzazalekErteke":\#(weight.map(String.init) ?? "null"),"SzovegesErtekelesRovidNev":\#(short.map { "\"\($0)\"" } ?? "null"),"OsztalyCsoport":{"Uid":"123"},"SortIndex":0}"#
}

/// Grades from KRÉTA-shaped JSON, through the mapping the app uses.
func grades(_ items: String...) throws -> [Grade] { try (decode("[\(items.joined(separator: ","))]") as [Ertekeles]).map(Grade.init(kreta:)) }

/// Absences, homework, tests and messages from KRÉTA-shaped JSON, through the app's mapping.
func absences(_ json: String) throws -> [Absence] { try (decode(json) as [Mulasztas]).map(Absence.init(kreta:)) }
func homework(_ json: String) throws -> [Homework] { try (decode(json) as [HaziFeladat]).map(Homework.init(kreta:)) }
func announcedTests(_ json: String) throws -> [AnnouncedTest] { try (decode(json) as [Szamonkeres]).map(AnnouncedTest.init(kreta:)) }
func notices(_ json: String) throws -> [Message] { try (decode(json) as [FaliujsagElem]).map(Message.init(kreta:)) }
func notes(_ json: String) throws -> [Message] { try (decode(json) as [Feljegyzes]).map(Message.init(kreta:)) }
func inbox(_ json: String) throws -> [Message] { try (decode(json) as [PostaladaElem]).map(Message.init(kreta:)) }

/// One row of each list, as KRÉTA sends it.
let absenceRow = #"{"Uid":"77","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}"#
let homeworkRow = #"{"Uid":"h1","Tantargy":\#(subjectJSON),"FeladasDatuma":"2026-11-20T08:00:00Z","HataridoDatuma":"2026-11-25T08:00:00Z"}"#
let testRow = #"{"Uid":"t1","Datum":"2026-11-26T08:00:00Z","BejelentesDatuma":"2026-11-20T08:00:00Z","Tantargy":\#(subjectJSON),"Temaja":"Törtek"}"#

/// A grade built directly.
func grade(_ id: String, _ number: Int?, _ weight: Int? = 100, on day: Date, subject: String = "mat", kind: Grade.Kind = .midYear,
           value: Grade.Value = .grade) -> Grade {
    Grade(id: id, date: day, recorded: day, subject: Subject(id: subject, raw: subject), kind: kind, value: value, number: number, weight: weight)
}

/// The `i`th day's grade from `day` on; its id is the subject, the day's number and the kind.
func pg(_ i: Int, _ n: Int?, _ w: Int?, subject: String = "mat", kind: Grade.Kind = .midYear, value: Grade.Value = .grade,
        on day: Date = budapest(2026, 10, 1)) -> Grade {
    grade("\(subject)\(i)\(kind)", n, w, on: day.adding(days: i), subject: subject, kind: kind, value: value)
}

/// A lesson built directly; times are minutes after `day` midnight (local).
func lesson(_ uid: String, day: Date, from: Int, minutes: Int = 45, number: Int? = 1, subject: String = "matematika",
            cancelled: Bool = false, substitute: String? = nil, event: Bool = false) -> Lesson {
    let start = day.addingTimeInterval(Double(from) * 60)
    return Lesson(id: uid, kind: event ? .event : .lesson, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                  subject: event ? nil : Subject(id: "s-\(subject)", raw: subject), name: subject, number: number,
                  substitute: substitute, cancelled: cancelled, stateText: cancelled ? "Elmaradt" : "Naplózott")
}

/// Midnight of a date in Budapest, independent of the test machine's time zone.
func budapest(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Budapest")!
    return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

func widgetLesson(_ subject: String, _ start: Date, minutes: Int = 45, cancelled: Bool = false) -> WidgetLesson {
    WidgetLesson(subject: subject, room: nil, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                 number: nil, cancelled: cancelled, substituted: false)
}

/// Every week of these lessons, as downloaded today: what tests of verified timetables pass as `verified`.
func weeks(_ lessons: [Lesson]) -> Set<Date> { Set(lessons.map(\.start.startOfWeek)) }

/// What the absences' `StaleRow` says (`AppStore.staleNote`).
func absencesNote(_ s: Snapshot, syncFailed: Bool) -> String? {
    ListState.staleNote(failed: ListState.status("absences", data: s, loading: false, syncFailed: syncFailed) == .failed, isEmpty: s.absences.isEmpty)
}

/// What an earlier sync left on disk.
func cachedSnapshot(_ name: String = "Nagy László", age: TimeInterval = 3600) -> Snapshot {
    var s = Snapshot()
    s.studentName = name
    s.updated = Date().addingTimeInterval(-age)
    return s
}

/// A snapshot written and read back as the cache file is; `edit` changes the JSON between the two (a file of another version).
func reloaded(_ s: Snapshot, edit: ((inout [String: Any]) -> Void)? = nil) throws -> Snapshot {
    let e = JSONEncoder(), d = JSONDecoder()
    e.dateEncodingStrategy = .iso8601
    d.dateDecodingStrategy = .iso8601
    var data = try e.encode(s)
    if let edit {
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        edit(&json)
        data = try JSONSerialization.data(withJSONObject: json)
    }
    return try d.decode(Snapshot.self, from: data)
}

/// What a sync that brought `new` after `old` announces; `off`: the kinds switched off.
func news(_ old: Snapshot, _ new: Snapshot, at now: Date = Date(), surprise: Bool = true, off: Set<String> = [],
          hidden: (Lesson) -> Bool = { _ in false }) -> [Notifier.Alert] {
    Notifier.changes(old: old, new: new, now: now, enabled: { !off.contains($0) }, surprise: surprise, isHidden: hidden)
}

/// A view in a window of its own, with iOS's animations on (the demo and its tests are without them): what it looks like from
/// moment to moment.
@MainActor final class Stage {
    let window: UIWindow
    private let animated = UIView.areAnimationsEnabled

    init(_ view: some View, _ size: CGSize) throws {
        window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: view)
        UIView.setAnimationsEnabled(true)
        window.isHidden = false
        window.layoutIfNeeded()
    }
    func close() {
        window.isHidden = true
        UIView.setAnimationsEnabled(animated)
    }

    /// A part of what is on the screen now, three bytes a pixel (`Motion.differing`); small, as what moves by half a point has other edges.
    func picture(_ part: CGRect) throws -> [UInt8] {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (0.25, true, .standard)
        let image = UIGraphicsImageRenderer(size: part.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds.offsetBy(dx: -part.minX, dy: -part.minY), afterScreenUpdates: false)
        }
        let cg = try #require(image.cgImage)
        var rgba = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let ctx = try #require(CGContext(data: &rgba, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return rgba.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
    }
}
