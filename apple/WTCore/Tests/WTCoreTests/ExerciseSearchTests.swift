import Foundation
import Testing
@testable import WTCore

struct ExerciseSearchTests {
    static func exercise(_ name: String, archived: Bool = false) -> Exercise {
        Exercise(id: name, name: name, kind: .weightReps, defaultRestSec: 90, weightStepKg: 2.5, notes: "", archived: archived)
    }

    let catalog = [
        exercise("Bench Press"),
        exercise("Жим лёжа"),
        exercise("Old Press", archived: true),
        exercise("Squat"),
    ]

    @Test func filterIgnoresCaseDiacriticsAndArchived() {
        #expect(ExerciseSearch.filter(catalog, query: "press").map(\.name) == ["Bench Press"])
        #expect(ExerciseSearch.filter(catalog, query: "жим лежа").map(\.name) == ["Жим лёжа"])
        #expect(ExerciseSearch.filter(catalog, query: "  ").map(\.name) == ["Bench Press", "Жим лёжа", "Squat"])
    }

    @Test func createIsOfferedUnlessExactNameExists() {
        #expect(ExerciseSearch.canCreate(catalog, query: "Жим"))
        #expect(!ExerciseSearch.canCreate(catalog, query: " squat "))
        #expect(!ExerciseSearch.canCreate(catalog, query: "   "))
        #expect(ExerciseSearch.canCreate(catalog, query: "Old Press"))
    }
}
