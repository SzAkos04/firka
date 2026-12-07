import Foundation

// MARK: - API models
// Property names are the KRÉTA JSON keys with the first letter lowercased
// (see `Kreta.apiDecoder`), so "SzamErtek" -> `szamErtek`.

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
    var tema: String?
    var tipus: NUD
    var mod: NUD?
    var ertekFajta: NUD
    var ertekeloTanarNeve: String?
    var szamErtek: Int?
    var szovegesErtek: String?
    var sulySzazalekErteke: Int?
    var szovegesErtekelesRovidNev: String?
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
    var rogzitoTanarNeve: String?
    var tipus: NUD?
    var kesesPercben: Int?
    var igazolasAllapota: String
    var igazolasTipusa: NUD?
    var id: String { uid }
}

/// Homework
struct HaziFeladat: Codable, Identifiable, Hashable {
    var uid: String
    var tantargy: Tantargy
    var rogzitoTanarNeve: String?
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
    var rogzitoTanarNeve: String?
    var orarendiOraOraszama: Int?
    var tantargy: Tantargy
    var temaja: String?
    var modja: NUD?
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
