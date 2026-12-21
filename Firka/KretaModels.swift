import Foundation

// MARK: - API models
// Property names are the KRÉTA JSON keys with the first letter lowercased
// (see `Kreta.apiDecoder`), so "SzamErtek" -> `szamErtek`.

/// #154 A label read if it can be: an odd value (a number for a text) is no label, not a lost row. Only on what
/// describes a row (a topic, a teacher, a mode, a lateness's minutes), never on what it is (a grade's value, its weight,
/// kind, subject or date): an unreadable one of those still fails the row.
@propertyWrapper struct Lenient<T: Codable & Hashable>: Codable, Hashable {
    var wrappedValue: T?
    init(wrappedValue: T?) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws { wrappedValue = try? T(from: decoder) }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(wrappedValue)
    }
}

/// The KRÉTA rows stay Sendable with their lenient labels (they cross from KretaClient's actor).
extension Lenient: Sendable where T: Sendable {}

extension KeyedDecodingContainer {
    /// A missing key is no label too.
    func decode<T>(_ type: Lenient<T>.Type, forKey key: Key) throws -> Lenient<T> {
        try decodeIfPresent(type, forKey: key) ?? Lenient(wrappedValue: nil)
    }
}

struct NUD: Codable, Hashable {  // KRÉTA's {Uid, Nev, Leiras} triple
    var uid: String?
    var nev: String?
    var leiras: String?
}

struct Tantargy: Codable, Hashable {
    var uid: String
    var nev: String
    var sortIndex: Int?
}

/// Grade
struct Ertekeles: Codable, Identifiable, Hashable {
    var uid: String
    var rogzitesDatuma: Date
    var keszitesDatuma: Date
    var tantargy: Tantargy
    @Lenient var tema: String?
    var tipus: NUD
    @Lenient var mod: NUD?
    var ertekFajta: NUD
    @Lenient var ertekeloTanarNeve: String?
    var szamErtek: Int?
    var szovegesErtek: String?
    var sulySzazalekErteke: Int?
    @Lenient var szovegesErtekelesRovidNev: String?
    var id: String { uid }
}

/// Timetable entry (lesson or school-calendar event)
struct Ora: Codable, Identifiable, Hashable {
    var uid: String
    var datum: Date
    var kezdetIdopont: Date
    var vegIdopont: Date
    var nev: String?
    var oraszam: Int?
    var tantargy: Tantargy?
    var tanarNeve: String?
    var helyettesTanarNeve: String?
    var teremNeve: String?
    var tema: String?
    var tipus: NUD
    var allapot: NUD?
    var tanuloJelenlet: NUD?
    var bejelentettSzamonkeresUid: String?
    var haziFeladatUid: String?
    var id: String { uid }
}

/// Absence / lateness
struct Mulasztas: Codable, Identifiable, Hashable {
    struct OraInfo: Codable, Hashable {
        var kezdoDatum: Date
        var vegDatum: Date
        var oraszam: Int?
    }
    var uid: String
    var tantargy: Tantargy
    var ora: OraInfo?
    var datum: Date
    @Lenient var rogzitoTanarNeve: String?
    var tipus: NUD?
    /// #170 an unreadable one is an unknown length: the lateness stays
    @Lenient var kesesPercben: Int?
    var igazolasAllapota: String
    @Lenient var igazolasTipusa: NUD?
    var id: String { uid }
}

/// Homework
struct HaziFeladat: Codable, Identifiable, Hashable {
    var uid: String
    var tantargy: Tantargy
    @Lenient var rogzitoTanarNeve: String?
    var szoveg: String?
    var feladasDatuma: Date
    var hataridoDatuma: Date
    var isMegoldva: Bool?
    var id: String { uid }
}

extension Ora {
    /// The lessons starting in [from, to): drops the extra day asked for around a week.
    static func keep(_ items: [Ora], from: Date, to: Date) -> [Ora] {
        items.filter { $0.kezdetIdopont >= from && $0.kezdetIdopont < to && ($0.tipus.nev == "TanevRendjeEsemeny" || $0.kezdetIdopont < $0.vegIdopont) }
    }
}

/// Announced test
struct Szamonkeres: Codable, Identifiable, Hashable {
    var uid: String
    var datum: Date
    var bejelentesDatuma: Date
    @Lenient var rogzitoTanarNeve: String?
    var orarendiOraOraszama: Int?
    var tantargy: Tantargy
    @Lenient var temaja: String?
    @Lenient var modja: NUD?
    var id: String { uid }
}

/// Notice board item
struct FaliujsagElem: Codable, Identifiable, Hashable {
    var uid: String
    var rogzitoNeve: String?
    var ervenyessegKezdete: Date
    var cim: String?
    var tartalom: String?
    var id: String { uid }
}

/// Teacher's note
struct Feljegyzes: Codable, Identifiable, Hashable {
    var uid: String
    var cim: String?
    var datum: Date
    var keszitoTanarNeve: String?
    var tartalom: String?
    var tartalomFormazott: String?
    var tipus: NUD?
    var id: String { uid }
}

/// Class group; its "OktatasNevelesiFeladat" uid is needed for class averages.
struct OsztalyCsoport: Decodable {
    var oktatasNevelesiFeladat: NUD?
    var isAktiv: Bool?
}

/// Per-subject class average
struct OsztalyAtlag: Decodable {
    var tantargy: Tantargy
    var osztalyCsoportAtlag: Double?
}

/// Teacher message from the KRÉTA messaging service (eugyintezes.e-kreta.hu), "postaláda".
struct PostaladaElem: Codable, Identifiable, Hashable {
    struct Uzenet: Codable, Hashable {
        var azonosito: Int
        var kuldesDatum: Date
        var feladoNev: String?
        var feladoTitulus: String?
        var targy: String?
        var szoveg: String?
        var csatolmanyok: [Csatolmany]?
    }
    struct Tipus: Codable, Hashable { var kod: String? }

    var azonosito: Int
    var isElolvasva: Bool?
    var isToroltElem: Bool?
    var tipus: Tipus?
    var uzenet: Uzenet
    var id: String { "p\(azonosito)" }
}

struct Csatolmany: Codable, Hashable, Identifiable {
    var azonosito: Int
    var fajlNev: String
    var id: Int { azonosito }

    var downloadURL: URL { URL(string: "https://eugyintezes.e-kreta.hu/api/v1/dokumentumok/uzenetek/\(azonosito)")! }
}

struct TanuloAdatlap: Codable {
    var nev: String
    var intezmenyNev: String?
}
