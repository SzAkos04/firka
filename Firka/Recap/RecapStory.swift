import Foundation

/// What a page says, as told to the student: its title, then sentence after sentence. `**…**`: the numbers that matter.
struct RecapStory: Hashable {
    var title: String
    var says: [String]

    /// As VoiceOver reads it.
    var spoken: String { ([title] + says).joined(separator: " ").replacingOccurrences(of: "**", with: "") }
}

extension RecapCopy {
    /// What the page's picture shows beyond its words, for VoiceOver; empty where the words say it all.
    static func pictured(_ page: RecapPage, _ r: YearRecap) -> String {
        let items: [String], intro: String
        switch page {
        case .top:
            (intro, items) = (RecapTopPage.heading(r.top) + ": ", r.top.dropFirst().map { "\($0.subject.name) \($0.average.hu2)" })
        case .duel:
            (intro, items) = ("Az osztályátlaghoz képest: ", (r.duel?.rows ?? []).sorted { $0.lead > $1.lead }.map {
                "\($0.subject.name) " + ($0.lead == 0 ? "ugyanannyi" : ($0.lead > 0 ? "plusz " : "mínusz ") + abs($0.lead).hu2)
            })
        case .rhythm:
            // Monday first; the weekend only with fives on it
            (intro, items) = ("Ötösök naponként: ", (r.rhythm?.week ?? []).enumerated().filter { $0.offset < 5 || $0.element > 0 }
                .map { "\(Calendar.hu.weekdaySymbols[($0.offset + 1) % 7]) \($0.element)" })
        case .guess:  // once answered
            (intro, items) = ("", zip(["Egyes", "kettes", "hármas", "négyes", "ötös"], r.counts).map { "\($0): \($1)" })
        default: return ""
        }
        return items.isEmpty ? "" : intro + items.joined(separator: ", ") + "."
    }

    /// The title and the facts fit how the year went, good or hard; `line`, the joke, closes them. `guess`: the grade tapped on
    /// the question's page. Numbers never take a suffix of their own ("3,93-ra"): it would have to follow how they are said.
    static func story(_ page: RecapPage, _ r: YearRecap, guess: Int? = nil) -> RecapStory {
        let (title, facts) = facts(page, r, guess: guess)
        // "IKT projektmunka I." at a sentence's end brings the full stop with it
        let end = { (s: String) in s.replacingOccurrences(of: ".**.", with: ".**").replacingOccurrences(of: "..", with: ".") }
        return RecapStory(title: end(title), says: (facts + [guess.map { guessed($0, r) } ?? line(page, r)]).map(end))
    }

    private static func facts(_ page: RecapPage, _ r: YearRecap, guess: Int?) -> (String, [String]) {
        switch page {
        case .intro:
            return (r.firstName.isEmpty ? "Szia!" : "Szia, \(r.firstName)!",
                    ["Vége a tanévnek.", "Volt benne jó nap" + (r.gradeCount == 0 ? " és rossz nap is." : ", rossz nap és \(r.gradeCount >= 50 ? "rengeteg jegy" : "néhány jegy is").")])
        case .numbers:
            let more = [r.homeworkCount > 0 ? "**\(r.homeworkCount) házi feladatot**" : nil, r.testCount > 0 ? "**\(r.testCount) bejelentett dolgozatot**" : nil]
                .compactMap { $0 }
            return (r.gradeCount == 0 ? r.otherCount > 0 ? "Idén \(r.otherCount) értékelést kaptál." : "Idén egyetlen évközi jegyet sem kaptál." : "Ennyi jegyet kaptál idén:",  // the picture tells it
                    more.isEmpty ? [] : ["Közben túléltél \(more.joined(separator: " és "))."])
        case .guess:
            guard let guess else { return ("Szerinted melyik jegyet kaptad a legtöbbször?", []) }
            let from = r.modes.map { ["egyesből", "kettesből", "hármasból", "négyesből", "ötösből"][$0 - 1] }, most = r.counts.max() ?? 0
            guard let first = from.first else { return ("Itt nem lehetett nyerni.", []) }
            let winners = from.count == 1 ? first : from.count == 2 ? "\(first) és \(from[1])" : "több jegyből"
            if r.modes.contains(guess) {
                return ("Eltaláltad!", [from.count == 1 ? "Tényleg \(winners) volt a legtöbb: **\(most)**." : "Igaz, holtverseny lett: \(winners) is **\(most)** volt."])
            }
            let mine = r.counts[guess - 1], to = ["egyesre", "kettesre", "hármasra", "négyesre", "ötösre"][guess - 1]
            return (from.count == 1 && abs(guess - r.modes[0]) == 1 ? "Majdnem!" : "Ezt nem találtad el.",
                    ["Te **\(to)** tippeltél, de abból \(mine == 0 ? "egy sem" : "csak **\(mine)**") volt.", "\(winners.capitalizedFirst) viszont **\(most)**."])
        case .top:
            guard let s = r.top.first else { return ("A legjobb tárgyaid", []) }
            return (s.average.hundredths >= 350 ? "\(the(s.subject).capitalizedFirst) vezeti a listádat." : "Idén \(the(s.subject)) ment a legjobban.",
                    ["Az átlagod **\(s.average.hu2)** lett\(s.fives > 0 ? ", és **\(s.fives) ötöst** szereztél belőle" : "")."])
        case .streak:
            guard let s = r.streak else { return ("Az ötöseid", []) }
            let oneDay = Calendar.hu.isDate(s.from, inSameDayAs: s.to)
            return (s.length >= 6 ? "Volt, amikor nem lehetett megállítani." : "Volt egy jó szériád.",
                    ["**\(s.length) ötöst** kaptál egymás után, " + (oneDay ? "mindet ugyanazon a napon." : "\(s.from.hu("MMMMd")) és \(s.to.hu("MMMMd")) között.")])
        case .comeback:
            guard let c = r.comeback else { return ("Az év fordítása", []) }
            return ("\(the(c.subject).capitalizedFirst) nem adta magát könnyen.",
                    ["Volt, hogy csak **\(c.from.hu2)** volt az átlagod.", "Nem hagytad annyiban: a végére **\(c.to.hu2)** lett belőle."] + (c.to >= 3 || c.from < 2 && c.to >= 2 && !r.isFailed(c.subject) ? ["Erre büszke lehetsz."] : []))
        case .rhythm:
            guard let t = r.rhythm else { return ("A te napod", []) }
            let month = t.month.hu("MMMM")
            return ("A \(Calendar.hu.weekdaySymbols[t.weekday - 1]) a te napod.",
                    ["A \(Calendar.hu.weekdaySymbols[t.weekday - 1])i napokon összesen **\(t.weekdayFives) ötöst** kaptál, ennél többet egyik másikon sem.", "A legsűrűbb hónapod \(startsWithVowel(month) ? "az" : "a") \(month) volt, **\(t.monthGrades) jeggyel**."])
        case .pressure:
            guard let p = r.pressure else { return ("Nagy tét, kis tét", []) }
            let gap = (p.big - p.small).hundredths
            return (gap >= 20 ? "Ha tétje van, jobban teljesítesz." : gap <= -20 ? p.small >= 3.5 ? "A kis jegyekben vagy igazán erős." : "A kis jegyek jobban mentek." : "Neked mindegy, mekkora a tét.",
                    ["A nagydolgozataid átlaga **\(p.big.hu2)**, a kis jegyeidé **\(p.small.hu2)** lett."])
        case .duel:
            guard let d = r.duel else { return ("Te és az osztályátlag", []) }
            let title = d.won == d.lost ? "Döntetlent játszottál az osztályátlaggal." : d.won < d.lost ? "Az osztályátlag idén erősebb volt."
                : d.lost == 0 ? "Az osztályátlag egyszer sem győzött\u{A0}le." : "Legyőzted az osztályátlagot."
            let score = switch (d.won, d.lost) {
            case (0, 0): "Minden tárgyból ugyanott végeztetek."
            case (_, 0): "**\(d.won) tárgyból** jobb voltál nála, és egyikből sem gyengébb."
            default: "**\(d.won) tárgyból** te voltál jobb, **\(d.lost) tárgyból** ő."
            }
            return (title, [score])  // by how much: the picture under it
        case .missed:
            let m = r.missed, minutes = (m.unknownLates > 0 ? "legalább " : "") + "**\(m.lateMinutes) percet**"
            let late = m.lates == 0 ? nil : "\(m.lates == 1 ? "**Egyszer**" : "**\(m.lates) alkalommal**") késtél" + (m.lateMinutes > 0 ? "\(m.lates == 1 ? "," : ", összesen") \(minutes)." : ".")
            if m.lessons == 0 { return (late == nil ? "Minden órán ott voltál, időben." : "Egyetlen órát sem hagytál ki.", [late ?? "Se hiányzás, se késés egész évben."]) }
            return (m.lessons > 20 ? "\(m.lessons) órán át üresen állt a széked." : "Alig hiányoztál.",
                    (m.lessons > 20 ? [] : ["Összesen **\(m.lessons) óráról** maradtál távol."]) + [late ?? "Viszont egyszer sem késtél."])
        case .nemesis:
            guard let s = r.nemesis else { return ("Az év ellenfele", []) }
            let hard = s.average.hundredths < 350
            return (hard ? "\(the(s.subject).capitalizedFirst) nem könnyítette meg a dolgod." : "És ott volt még \(the(s.subject)).",
                    ["Ebből lett a legalacsonyabb az átlagod: **\(s.average.hu2)**."] + (hard ? ["De ezt a tanévet is végigcsináltad vele."] : []))
        case .reportCard:
            let up = r.reportCard.filter { RecapReportCardPage.step($0) > 0 }.count
            return ("Ezt viszed haza.", (r.reportAverage.map { ["A bizonyítványod átlaga **\($0.hu2)**."] } ?? []) + failed(r)
                + (up > 0 ? ["Félév óta **\(up) tárgyból** javítottál."] : []))
        case .persona: return ("Ha egy szóval kellene leírni téged:", [])
        case .summary:
            let name = r.firstName.isEmpty ? "" : ", \(r.firstName)", a = r.average?.hundredths ?? 300
            if !r.failed.isEmpty {
                let best = r.top.first { $0.average >= 3 }
                return ("Nehéz év volt, de a végére értél\(name).",
                        [best.map { "Ami a legjobban ment: **\($0.subject.name)**." } ?? "Egyetlen évről szól, nem az összesről."])
            }
            return (a >= 350 ? "Szép év volt\(name)." : a >= 250 ? "Megcsináltad\(name)." : "Nehéz év volt, de a végére értél\(name).",
                    ["Ezt a tanévet már senki sem veheti el tőled."])
        }
    }

    /// Said once and plainly, with what was passed beside it.
    private static func failed(_ r: YearRecap) -> [String] {
        let failed = r.failed.count, passed = r.passed.count
        guard failed > 0 else { return [] }
        let count = { (n: Int) in n == 1 ? "egy" : "\(n)" }
        if !r.unfinished, failed == r.reportCard.filter({ !$0.conduct }).count { return ["Idén egyik tárgy sem sikerült."] }
        return ["**\(count(failed).capitalizedFirst) tárgy** nem sikerült" + (passed == 0 ? "." : ", **\(count(passed))** viszont igen.")]
    }

    /// "a matematika", "az angol nyelv": as in the middle of a sentence; a name of the student's own stays as it is.
    /// "az állampolgári ismeretek tárgy": the sentences are in the singular, a name in the plural needs a word to agree with.
    static func the(_ s: Subject) -> String {
        var name = s.name
        let first = name.prefix { !$0.isWhitespace }, rest = first.dropFirst()
        let ownArticle = ["a", "az"].contains(first.lowercased()) && first.count < name.count  // "A munka világa"
        // "IKT", "PLC", "II." keep their capitals
        if ownArticle || name == s.raw.capitalizedFirst && rest.contains(where: \.isLowercase) && !rest.contains(where: \.isUppercase) {
            name = name.prefix(1).lowercased() + name.dropFirst()
        }
        return (ownArticle ? "" : startsWithVowel(String(first)) ? "az " : "a ") + name + (isPlural(name) ? " tárgy" : "")
    }

    /// As it is said: "1." (első), "5." (ötödik), "NC" (en-cé), but "II." (második).
    private static func startsWithVowel(_ word: String) -> Bool {
        if ["II.", "III.", "IV."].contains(word) { return false }
        if word == "V." { return true }
        if word.first?.isNumber == true { return word.hasPrefix("5") || word.prefix(while: \.isNumber) == "1" }
        let vowels = "aáeéiíoóöőuúüű", lower = word.lowercased()
        if word.count > 1, word == word.uppercased(), !lower.contains(where: vowels.contains) { return "flmnrsxy".contains(lower.prefix(1)) }
        return vowels.contains(lower.prefix(1))
    }

    /// "ismeretek", "alapok I.", "alapjai", but not "ének" or "játék".
    private static func isPlural(_ name: String) -> Bool {
        let word = name.split(separator: " ").last { !$0.allSatisfy { "IVX.0123456789".contains($0) } }?.lowercased() ?? ""
        return ["ek", "ok", "ak", "ök", "ák", "ék", "jai", "jei"].contains(where: word.hasSuffix)
            && !["ének", "játék", "matek", "szak"].contains(where: word.hasSuffix)
    }
}
