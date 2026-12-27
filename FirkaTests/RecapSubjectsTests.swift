import Foundation
import Testing
@testable import Firka

/// Subjects as Hungarian schools teach them, by the names in the national and the vocational curricula (a technikum of
/// engineering, of catering and health, a school of music), written as KRÉTA sends them: mostly in lower case, but a
/// school may type a capital, an acronym or an ordinal.
enum RealSubjects {
    static let primary = ["magyar nyelv és irodalom", "matematika", "környezetismeret", "természettudomány", "hon- és népismeret", "történelem",
                          "állampolgári ismeretek", "etika", "hit- és erkölcstan", "ének-zene", "vizuális kultúra", "technika és tervezés",
                          "digitális kultúra", "testnevelés", "angol nyelv", "drámajáték", "közösségi nevelés", "gyógytestnevelés"]
    static let grammar = ["magyar nyelv", "irodalom", "matematika", "történelem", "fizika", "kémia", "biológia", "földrajz", "testnevelés és sport",
                          "digitális kultúra", "mozgóképkultúra és médiaismeret", "1. idegen nyelv", "2. idegen nyelv", "latin nyelv", "etika", "ének-zene"]
    static let bilingual = ["matematika angol nyelven", "történelem német nyelven", "célnyelvi civilizáció", "német nemzetiségi nyelv és irodalom",
                            "német nemzetiségi népismeret", "szlovák nyelv", "kínai nyelv", "horvát nemzetiségi nyelv"]
    static let engineering = ["Műszaki rajz alapjai", "Gépészeti alapismeretek", "Villamos alapismeretek", "Munkavállalói ismeretek", "Munkavállalói idegen nyelv",
                              "Anyag- és gyártásismeret", "A programozás alapjai", "Ipari robotok alkalmazásának alapjai", "PLC programozás", "NC technológia"]
    static let computing = ["Informatikai és távközlési alapok I.", "Programozási alapok", "IKT projektmunka I.", "Adatbázis-kezelés I.", "Webprogramozás",
                            "Szoftvertesztelés", "Asztali és mobil alkalmazások fejlesztése és tesztelése", "SQL alapok", "Szakmai angol"]
    static let services = ["A munka világa", "Az ételkészítés alapjai", "A vendégtéri értékesítés alapjai", "Egészségügyi ismeretek", "Gyógyszertani alapok",
                           "Alkalmazott kémia gyakorlat", "Szépészeti informatika", "Gazdálkodási ismeretek", "Egybefüggő szakmai gyakorlat"]
    static let arts = ["szolfézs", "zongora", "zeneelmélet", "zenetörténet-zeneirodalom", "kamarazene", "népi ének", "franciakürt", "néptánc",
                       "latin-amerikai táncok", "szabadkézi rajz", "művészettörténet", "rajz-festés-mintázás"]
    static let all = primary + grammar + bilingual + engineering + computing + services + arts
}

@Suite("Recap: real subjects")
struct RecapSubjectsTests {
    private func subject(_ raw: String) -> Subject { Subject(id: raw, raw: raw) }
    private func emoji(_ raw: String) -> String { RecapCopy.emoji(subject(raw)) }
    private func jokes(_ page: RecapPage, _ raw: String) -> [String] {
        var r = YearRecap.sample
        let s = YearRecap.Score(subject: subject(raw), average: page == .top ? 4.6 : 2.1, fives: 3)
        if page == .top { r.top = [s] } else { r.nemesis = s }
        return RecapCopy.variants(page, r)
    }

    @Test("a, az or the name's own article, as it is said", arguments: [
        ("matematika", "a matematika"), ("angol nyelv", "az angol nyelv"), ("Ének-zene", "az ének-zene"),
        ("1. idegen nyelv", "az 1. idegen nyelv"), ("2. idegen nyelv", "a 2. idegen nyelv"), ("I. idegen nyelv", "az I. idegen nyelv"),
        ("II. idegen nyelv", "a II. idegen nyelv"), ("IKT projektmunka I.", "az IKT projektmunka I."), ("PLC programozás", "a PLC programozás"),
        ("NC technológia", "az NC technológia"), ("TESTNEVELÉS", "a TESTNEVELÉS"), ("3D modellezés", "a 3D modellezés"),
        ("A munka világa", "a munka világa"), ("a munka világa", "a munka világa"), ("E-kereskedelem", "az e-kereskedelem"),
    ])
    func article(_ raw: String, _ said: String) { #expect(RecapCopy.the(subject(raw)) == said) }

    @Test("a name in the plural gets a singular word to go with the sentence's verb", arguments: [
        ("állampolgári ismeretek", "az állampolgári ismeretek tárgy"), ("Informatikai és távközlési alapok I.", "az informatikai és távközlési alapok I. tárgy"),
        ("Az ételkészítés alapjai", "az ételkészítés alapjai tárgy"), ("latin-amerikai táncok", "a latin-amerikai táncok tárgy"),
        ("népi ének", "a népi ének"), ("drámajáték", "a drámajáték"), ("fizika", "a fizika"), ("matek", "a matek"),
    ])
    func plural(_ raw: String, _ said: String) { #expect(RecapCopy.the(subject(raw)) == said) }

    @Test("every real subject has one article and a sentence without a doubled one")
    func sentences() {
        for raw in RealSubjects.all {
            let said = RecapCopy.the(subject(raw))
            #expect(said.hasPrefix("a ") || said.hasPrefix("az "), "\(said)")
            #expect(!said.hasPrefix("a a ") && !said.hasPrefix("a az ") && !said.hasPrefix("az a ") && !said.hasPrefix("az az "), "\(said)")
        }
    }

    @Test("music is no literature, painting or language, and is sung or played, not exhibited")
    func music() {
        for raw in ["ének-zene", "szolfézs", "zeneelmélet", "zenetörténet-zeneirodalom", "kamarazene", "népi ének"] {
            #expect(emoji(raw) == "🎵", "\(raw)")
            #expect(jokes(.top, raw).contains { $0.contains("koncert") } && !jokes(.top, raw).contains { $0.contains("kiállítás") || $0.contains("költő") }, "\(raw)")
            #expect(!jokes(.nemesis, raw).contains { $0.contains("költő") || $0.contains("kötelező") }, "\(raw)")
        }
        #expect(jokes(.top, "vizuális kultúra").contains { $0.contains("kiállítás") })
        #expect(emoji("latin-amerikai táncok") == "📚" && emoji("franciakürt") == "📚")
    }

    @Test("every language is one, grammar isn't; the trades' programming is computers")
    func themes() {
        for raw in ["1. idegen nyelv", "latin nyelv", "szlovák nyelv", "kínai nyelv", "horvát nemzetiségi nyelv", "Szakmai angol", "Munkavállalói idegen nyelv"] {
            #expect(emoji(raw) == "💬", "\(raw)")
        }
        #expect(emoji("magyar nyelv") == "📚" && emoji("matematika angol nyelven") == "📐" && emoji("történelem német nyelven") == "🏛️")
        for raw in ["Programozási alapok", "Webprogramozás", "Adatbázis-kezelés I.", "Szoftvertesztelés", "Szépészeti informatika", "digitális kultúra"] {
            #expect(emoji(raw) == "💻", "\(raw)")
        }
        #expect(emoji("Műszaki rajz alapjai") == "📚" && emoji("rajz-festés-mintázás") == "🎨" && emoji("Alkalmazott kémia gyakorlat") == "🧪")
    }

    @Test("physical education for health reasons isn't joked about: no bench, no running, no rope")
    func gyogytestneveles() {
        for raw in ["gyógytestnevelés", "könnyített testnevelés"] {
            #expect(emoji(raw) == "⚽️")
            for page in [RecapPage.top, .nemesis] { #expect(jokes(page, raw) == jokes(page, "etika"), "\(raw)") }
        }
        #expect(jokes(.nemesis, "testnevelés és sport") != jokes(.nemesis, "etika"))
    }
}
