import Foundation

// STUB, package 2: what kind of student the year shows.

enum Persona: String, CaseIterable {
    case average

    var name: String { "Arany középút" }
    var emoji: String { "👌" }
    var text: String { "Se túl sok, se túl kevés." }
    var gradient: RecapGradient { .gold }
}

extension YearRecap {
    var persona: Persona { .average }
}
