import Foundation
import Testing
@testable import Firka

@Suite("KRÉTA JSON decoding")
struct DecodingTests {
    @Test("dates in every format KRÉTA uses", arguments: [
        "2025-11-21T07:00:00Z", "2025-11-21T07:00:00.123Z", "2025-11-21T08:00:00", "2025-11-21T08:00:00.5", "2025-11-21",
    ])
    func dates(_ s: String) {
        #expect(Kreta.parseDate(s) != nil)
    }

    /// Each date must be the formatters' own, to the bit: a grade read a hair off would be another grade.
    @Test("KRÉTA's dates are read the quick way, exactly as the formatters read them")
    func quickDates() throws {
        for s in ["2025-11-21T07:00:00Z", "2025-11-21T07:00:00.5Z", "2025-11-21T07:00:00.123Z", "2025-11-21T07:00:00.1239999Z", "2026-07-01T08:00:00", "2026-11-18T09:50:50",
                  "2026-11-18T09:50:50.5", "2026-07-01T09:50:50.1239999", "2025-11-21", "2026-03-29", "2026-10-25"] {
            #expect(Kreta.quickDate(s) != nil && Kreta.quickDate(s) == Kreta.formattedDate(s), "\(s)")
        }
        // around both clock changes, in both writings: the hour that comes twice too
        for (month, day) in [(3, 29), (10, 25)] {
            for minute in stride(from: 0, to: 24 * 60, by: 15) {
                let s = String(format: "2026-%02d-%02dT%02d:%02d:07", month, day, minute / 60, minute % 60)
                #expect(Kreta.parseDate(s) == Kreta.formattedDate(s), "\(s)")
                #expect(Kreta.parseDate(s + "Z") == Kreta.formattedDate(s + "Z"), "\(s)Z")
            }
        }
        // anything else is left to them
        for s in ["2026-12-01T25:00:00Z", "2026-12-01T24:00:00Z", "2026-12-01T07:60:00Z", "2026-02-30T07:00:00Z", "2026-1-1T7:0:0Z", "12026-12-01T07:00:00Z",
                  "2026-12-01T07:00:00Zx", "2026-12-01T07:00:00.Z", "2026-12-01T07:00:00.1x3Z", "2026-12-01T07:00:00.", "2026-10-25T02:30:00.5", "2026-12-01T07:00:00+01:00", "2026-02-30", "1980-09-28", "2025-1-1", "Z", ""] {
            #expect(Kreta.quickDate(s) == nil && Kreta.parseDate(s) == Kreta.formattedDate(s), "\(s)")
        }
    }

    @Test func badDateIsRejected() {
        #expect(Kreta.parseDate("nem dátum") == nil)
        #expect(throws: DecodingError.self) { let _: [Ertekeles] = try decode("[\(gradeJSON("x", 5, 100, date: "tegnap"))]") }
    }

    @Test func grade() throws {
        let g = try (decode("[\(gradeJSON("a", 5, 200))]") as [Ertekeles]).at(0)
        #expect(g.szamErtek == 5 && g.sulySzazalekErteke == 200 && g.tantargy.uid == "1,MAT")
        #expect(g.mod?.leiras == "Írásbeli röpdolgozat" && g.ertekeloTanarNeve == "Kovács Anna")
    }

    @Test("one malformed item doesn't wipe the list")
    func lossyList() throws {
        let broken = gradeJSON("bad", 3, 100).replacingOccurrences(of: #""Tipus":{"Uid":"1,evkozi_jegy_ertekeles","Nev":"evkozi_jegy_ertekeles","Leiras":"x"},"#, with: "")
        let items: [Lossy<Ertekeles>] = try decode("[\(gradeJSON("ok1", 5, 100)),\(broken),\(gradeJSON("ok2", 4, 100))]")
        #expect(items.compactMap(\.value).map(\.uid) == ["ok1", "ok2"])
    }

    @Test func lessonAndSchoolEvent() throws {
        let lessons: [Ora] = try decode(#"""
        [{"Uid":"1234,TanitasiOra,2025-11-21T00:00:00Z","Datum":"2025-11-20T23:00:00Z","KezdetIdopont":"2025-11-21T07:00:00Z","VegIdopont":"2025-11-21T07:45:00Z","Nev":"matematika","Oraszam":1,"Tantargy":\#(subjectJSON),"TanarNeve":"Kovács Anna","TeremNeve":"112","Tipus":{"Uid":"2,TanitasiOra","Nev":"TanitasiOra","Leiras":"Tanítási óra"},"TanuloJelenlet":null,"Allapot":{"Uid":"2,Elmaradt","Nev":"Elmaradt","Leiras":"Elmaradt"},"HelyettesTanarNeve":null,"Csatolmanyok":[]},
         {"Uid":"9,TanevRendjeEsemeny","Datum":"2025-11-20T23:00:00Z","KezdetIdopont":"2025-11-20T23:00:00Z","VegIdopont":"2025-11-20T23:00:00Z","Nev":"Őszi szünet (Nem órarendi nap) (Hétfő)","Tipus":{"Uid":"3","Nev":"TanevRendjeEsemeny","Leiras":"x"},"Allapot":null,"Csatolmanyok":[]}]
        """#)
        let l = lessons.map(Lesson.init(kreta:))
        #expect(try l.at(0).cancelled && !l.at(0).isEvent && lessons.at(0).oraszam == 1)
        #expect(try lessons.at(0).vegIdopont.timeIntervalSince(lessons.at(0).kezdetIdopont) == 45 * 60)
        #expect(try l.at(1).isEvent && lessons.at(1).tantargy == nil && !l.at(1).cancelled)
    }

    @Test func classAveragesAndGroups() throws {
        let avg: [OsztalyAtlag] = try decode(#"[{"Uid":"1","Tantargy":\#(subjectJSON),"TanuloAtlag":4.5,"OsztalyCsoportAtlag":3.87}]"#)
        #expect(try avg.at(0).osztalyCsoportAtlag == 3.87)
        let groups: [OsztalyCsoport] = try decode(#"[{"Uid":"9","OktatasNevelesiFeladat":{"Uid":"1,Gimnazium","Nev":"Gimnazium"},"IsAktiv":true}]"#)
        #expect(try groups.at(0).oktatasNevelesiFeladat?.uid == "1,Gimnazium")
    }

    @Test("teacher message (postaláda) with attachment, camelCase keys")
    func inbox() throws {
        let m: [PostaladaElem] = try decode(#"[{"azonosito":334594519,"isElolvasva":false,"isToroltElem":false,"tipus":{"kod":"BEERKEZETT"},"uzenet":{"azonosito":60621037,"kuldesDatum":"2026-11-18T09:50:50","feladoNev":"Varga Szabolcs","szoveg":"<p>Kedves","targy":"Ne gyújts rá","csatolmanyok":[{"azonosito":98472557,"fajlNev":"Hírlevél.pdf"}]}}]"#)
        #expect(try m.at(0).id == "p334594519" && m.at(0).tipus?.kod == "BEERKEZETT")
        #expect(try m.at(0).uzenet.csatolmanyok?.first?.downloadURL.absoluteString == "https://eugyintezes.e-kreta.hu/api/v1/dokumentumok/uzenetek/98472557")
    }

    @Test func snapshotRoundTrip() throws {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.grades = try grades(gradeJSON("a", 5, 100))
        s.lessons = [lesson("l1", day: budapest(2026, 11, 23), from: 8 * 60)]
        s.messageList = try FirkaTests.inbox("[\(inboxJSON(5, read: false))]")
        s.messageSources = ["p"]
        s.updated = Date(timeIntervalSince1970: 1_800_000_000)
        let back = try reloaded(s)
        #expect(back.studentName == s.studentName && back.grades == s.grades && back.lessons == s.lessons && back.updated == s.updated)
        #expect(back.messageList == s.messageList && back.messageSources == s.messageSources)
    }
}

