import Foundation

// KRÉTA's API shapes (KretaModels.swift) onto the app's own models (Domain.swift). The only place that knows what
// KRÉTA's codes mean ("Elmaradt", "UresOra", "felevi_jegy_ertekeles", "Igazolando" …). A blank label is no label (`meaningful`);
// a name or an id is kept as it was sent (`unlessBlank`): the student's own names and hidden lessons are found by it.

extension Subject {
    init(kreta t: Tantargy) { self.init(id: t.uid, raw: t.nev, order: t.sortIndex) }
}

extension Lesson {
    init(kreta o: Ora) {
        let event = o.tipus.nev == "TanevRendjeEsemeny"
        self.init(id: o.uid, kind: event ? .event : .lesson, start: o.kezdetIdopont, end: o.vegIdopont,
                  subject: o.tantargy.map(Subject.init(kreta:)), name: o.nev?.unlessBlank ?? o.tipus.leiras, nameIsType: o.nev?.unlessBlank == nil ? true : nil, number: o.oraszam,
                  teacher: o.tanarNeve?.unlessBlank, substitute: o.helyettesTanarNeve?.unlessBlank, room: o.teremNeve, topic: o.tema?.meaningful,
                  cancelled: (o.allapot?.nev ?? "").lowercased().contains("elmarad") || o.tipus.nev == "UresOra",
                  stateText: o.allapot?.leiras?.meaningful,
                  attendance: o.tanuloJelenlet?.leiras?.meaningful.flatMap { $0 == "Nem definiált" ? nil : $0 },
                  testID: o.bejelentettSzamonkeresUid?.unlessBlank, homeworkID: o.haziFeladatUid?.unlessBlank)
    }
}

extension Grade {
    init(kreta g: Ertekeles) {
        let type = g.tipus.nev ?? ""
        let kind: Kind = type == "evkozi_jegy_ertekeles" ? .midYear : type.contains("felevi") ? .halfYear
            : type.contains("evvegi") ? .yearEnd : .other
        let value: Value = switch g.ertekFajta.nev { case "Osztalyzat": .grade; case "Szazalekos": .percent; default: .text }
        self.init(id: g.uid, date: g.keszitesDatuma, recorded: g.rogzitesDatuma, subject: Subject(kreta: g.tantargy),
                  kind: kind, value: value, number: g.szamErtek, text: g.szovegesErtek?.meaningful, shortText: g.szovegesErtekelesRovidNev?.meaningful,
                  weight: g.sulySzazalekErteke, credit: nil, topic: g.tema?.meaningful, mode: g.mod?.leiras?.meaningful, teacher: g.ertekeloTanarNeve?.unlessBlank,
                  kindText: g.tipus.leiras)
    }
}

extension Absence {
    init(kreta a: Mulasztas) {
        let state: State = switch a.igazolasAllapota { case "Igazolt": .excused; case "Igazolatlan": .unexcused; default: .pending }
        self.init(id: a.uid, subject: Subject(kreta: a.tantargy), date: a.datum, lessonStart: a.ora?.kezdoDatum,
                  lessonEnd: a.ora?.vegDatum, lessonNumber: a.ora?.oraszam,
                  late: a.tipus?.nev?.lowercased() == "keses" || (a.kesesPercben ?? 0) > 0,
                  lateMinutes: Absence.validLateMinutes(a.kesesPercben),
                  state: state, excuse: a.igazolasTipusa?.leiras?.meaningful, recordedBy: a.rogzitoTanarNeve?.unlessBlank)
    }
}

extension Homework {
    init(kreta h: HaziFeladat) {
        self.init(id: h.uid, subject: Subject(kreta: h.tantargy), teacher: h.rogzitoTanarNeve?.unlessBlank, html: h.szoveg,
                  given: h.feladasDatuma, due: h.hataridoDatuma, done: h.isMegoldva)
    }
}

extension AnnouncedTest {
    init(kreta t: Szamonkeres) {
        self.init(id: t.uid, date: t.datum, announced: t.bejelentesDatuma, subject: Subject(kreta: t.tantargy),
                  lessonNumber: t.orarendiOraOraszama, topic: t.temaja?.meaningful, mode: t.modja?.leiras?.meaningful, teacher: t.rogzitoTanarNeve?.unlessBlank)
    }
}

extension Attachment {
    init(kreta c: Csatolmany) { self.init(id: String(c.azonosito), name: c.fajlNev, url: c.downloadURL) }
}

extension Message {
    init(kreta n: FaliujsagElem) {
        self.init(id: "n" + n.uid, title: n.cim?.meaningful ?? "Üzenet", author: n.rogzitoNeve?.unlessBlank, date: n.ervenyessegKezdete, html: n.tartalom ?? "")
    }

    init(kreta f: Feljegyzes) {
        self.init(id: "f" + f.uid, title: f.cim?.meaningful ?? f.tipus?.leiras?.meaningful ?? "Feljegyzés", author: f.keszitoTanarNeve?.unlessBlank, date: f.datum,
                  html: f.tartalomFormazott?.meaningful ?? f.tartalom ?? "")
    }

    /// The list only has the first 100 characters; AppStore.fullMessage downloads the rest.
    init(kreta p: PostaladaElem) {
        let u = p.uzenet
        self.init(id: p.id, title: u.targy?.meaningful ?? "Üzenet", author: u.feladoNev?.unlessBlank, authorRole: u.feladoTitulus?.meaningful, date: u.kuldesDatum,
                  html: u.szoveg ?? "", attachments: (u.csatolmanyok ?? []).map(Attachment.init(kreta:)),
                  unread: p.isElolvasva == false)
    }
}
