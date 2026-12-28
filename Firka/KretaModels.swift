import Foundation

// MARK: - API models
// Property names are the KRÉTA JSON keys with the first letter lowercased
// (see `Kreta.apiDecoder`), so "SzamErtek" -> `szamErtek`.

/// A label read if it can be: an odd value (a number for a text) is no label, not a lost row. Only on what
/// describes a row (a topic, a teacher, a mode, a lateness's minutes), never on what it is (a grade's value, its weight,
/// kind, subject or date): an unreadable one of those still fails the row.
@propertyWrapper struct Lenient<T: Decodable>: Decodable {
    var wrappedValue: T?
    init(wrappedValue: T?) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws { wrappedValue = try? T(from: decoder) }
}

/// The KRÉTA rows stay Sendable with their lenient labels (they cross from KretaClient's actor).
extension Lenient: Sendable where T: Sendable {}

extension KeyedDecodingContainer {
    /// A missing key is no label too.
    func decode<T>(_ type: Lenient<T>.Type, forKey key: Key) throws -> Lenient<T> {
        try decodeIfPresent(type, forKey: key) ?? Lenient(wrappedValue: nil)
    }
}

struct NUD: Decodable {  // KRÉTA's {Uid, Nev, Leiras} triple
    var uid: String?
    var nev: String?
    var leiras: String?
}

struct Tantargy: Decodable {
    var uid: String
    var nev: String
    var sortIndex: Int?
}

/// Grade
struct Ertekeles: Decodable {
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
}

/// Timetable entry (lesson or school-calendar event)
struct Ora: Decodable {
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
}

/// Absence / lateness
struct Mulasztas: Decodable {
    struct OraInfo: Decodable {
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
    /// an unreadable one is an unknown length: the lateness stays
    @Lenient var kesesPercben: Int?
    var igazolasAllapota: String
    @Lenient var igazolasTipusa: NUD?
}

/// Homework
struct HaziFeladat: Decodable {
    var uid: String
    var tantargy: Tantargy
    @Lenient var rogzitoTanarNeve: String?
    var szoveg: String?
    var feladasDatuma: Date
    var hataridoDatuma: Date
    var isMegoldva: Bool?
}

extension Ora {
    /// The lessons starting in [from, to): drops the extra day asked for around a week.
    static func keep(_ items: [Ora], from: Date, to: Date) -> [Ora] {
        items.filter { $0.kezdetIdopont >= from && $0.kezdetIdopont < to && ($0.tipus.nev == "TanevRendjeEsemeny" || $0.kezdetIdopont < $0.vegIdopont) }
    }
}

/// Announced test
struct Szamonkeres: Decodable {
    var uid: String
    var datum: Date
    var bejelentesDatuma: Date
    @Lenient var rogzitoTanarNeve: String?
    var orarendiOraOraszama: Int?
    var tantargy: Tantargy
    @Lenient var temaja: String?
    @Lenient var modja: NUD?
}

/// Notice board item
struct FaliujsagElem: Decodable {
    var uid: String
    var rogzitoNeve: String?
    var ervenyessegKezdete: Date
    var cim: String?
    var tartalom: String?
}

/// Teacher's note
struct Feljegyzes: Decodable {
    var uid: String
    var cim: String?
    var datum: Date
    var keszitoTanarNeve: String?
    var tartalom: String?
    var tartalomFormazott: String?
    var tipus: NUD?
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

/// Teacher message from the KRÉTA messaging service (`Kreta.messaging`), "postaláda".
struct PostaladaElem: Decodable {
    struct Uzenet: Decodable {
        var azonosito: Int
        var kuldesDatum: Date
        var feladoNev: String?
        var feladoTitulus: String?
        var targy: String?
        var szoveg: String?
        var csatolmanyok: [Csatolmany]?
    }
    struct Tipus: Decodable { var kod: String? }

    var azonosito: Int
    var isElolvasva: Bool?
    var isToroltElem: Bool?
    var tipus: Tipus?
    var uzenet: Uzenet
    var id: String { "p\(azonosito)" }
}

extension PostaladaElem {
    private enum Key: String, CodingKey {
        case azonosito, isElolvasva, isToroltElem, tipus, uzenet
        case uzenetAzonosito, uzenetKuldesDatum, uzenetFeladoNev, uzenetFeladoTitulus, uzenetTargy
    }
    /// The message is in `uzenet` in the inbox (`sajat`) and on its own; in the sent ones' list (`elkuldott`) its fields are the row's, without the text.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        azonosito = try c.decode(Int.self, forKey: .azonosito)
        isElolvasva = try c.decodeIfPresent(Bool.self, forKey: .isElolvasva)
        isToroltElem = try c.decodeIfPresent(Bool.self, forKey: .isToroltElem)
        tipus = try c.decodeIfPresent(Tipus.self, forKey: .tipus)
        uzenet = c.contains(.uzenetKuldesDatum)
            ? Uzenet(azonosito: try c.decode(Int.self, forKey: .uzenetAzonosito), kuldesDatum: try c.decode(Date.self, forKey: .uzenetKuldesDatum),
                     feladoNev: try c.decodeIfPresent(String.self, forKey: .uzenetFeladoNev), feladoTitulus: try c.decodeIfPresent(String.self, forKey: .uzenetFeladoTitulus),
                     targy: try c.decodeIfPresent(String.self, forKey: .uzenetTargy))
            : try c.decode(Uzenet.self, forKey: .uzenet)
    }
}

/// A kind of recipient; its whole row goes back with a message.
struct CimzettTipus: Codable, Hashable {
    var azonosito: Int
    var kod: String
    var leiras: String?
    var nev: String?
    var rovidNev: String?

    /// The kinds a student may write to: the code, where its people are listed, and the list's heading.
    static let writable = [(kod: "TANAR", path: "tanar", title: "Tanárok"), (kod: "IGAZGATOSAG", path: "igazgatosag", title: "Igazgatóság")]
}

/// Someone who works at the school.
struct Alkalmazott: Decodable {
    var kretaAzonosito: Int
    var nev: String

    private enum CodingKeys: CodingKey { case kretaAzonosito, nev }
    /// The id is read as a text too: never checked against the real server.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nev = try c.decode(String.self, forKey: .nev)
        if let n = try? c.decode(Int.self, forKey: .kretaAzonosito) { kretaAzonosito = n; return }
        guard let n = Int(try c.decode(String.self, forKey: .kretaAzonosito)) else {
            throw DecodingError.dataCorruptedError(forKey: .kretaAzonosito, in: c, debugDescription: "not a number")
        }
        kretaAzonosito = n
    }
}

/// A message to send.
struct UjUzenet: Encodable {
    struct Cimzett: Encodable {
        var azonosito: Int
        var kretaAzonosito: Int
        var nev: String
        var tipus: CimzettTipus
    }
    var cimzettLista: [Cimzett]
    var csatolmanyok: [String] = []
    var azonosito: Int
    var feladoNev: String
    var feladoTitulus: String
    var kuldesDatum: String
    var targy: String
    var szoveg: String
}

struct Csatolmany: Decodable {
    var azonosito: Int
    var fajlNev: String

    var downloadURL: URL { URL(string: "\(Kreta.messaging)/dokumentumok/uzenetek/\(azonosito)")! }
}

struct TanuloAdatlap: Decodable {
    var nev: String
    var intezmenyNev: String?
}
