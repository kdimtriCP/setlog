import Foundation
import Testing
@testable import WTCore
import WTProto

struct CatalogTests {
    let database = TemporaryDatabase()

    @Test(arguments: ExerciseKind.allCases)
    func exerciseRoundTripsThroughProto(kind: ExerciseKind) throws {
        let exercise = Exercise(
            id: "bench",
            name: "Bench Press",
            kind: kind,
            defaultRestSec: 120,
            weightStepKg: 2.5,
            notes: "flat",
            archived: true
        )
        #expect(try Exercise(exercise.proto) == exercise)
    }

    @Test func templateRoundTripsThroughProto() {
        let template = Template(
            id: "push",
            name: "Push",
            position: 2,
            items: [
                TemplateItem(
                    exerciseID: "bench",
                    position: 1,
                    targetSets: 3,
                    targetReps: 8,
                    restSec: 90,
                    supersetGroup: 0,
                    notes: ""
                ),
                TemplateItem(
                    exerciseID: "dips",
                    position: 2,
                    targetSets: 3,
                    targetReps: 12,
                    restSec: 0,
                    supersetGroup: 1,
                    notes: "slow"
                ),
            ],
            archived: false
        )
        #expect(Template(template.proto) == template)
    }

    @Test func unspecifiedKindIsRejected() {
        let proto = Setlog_V1_Exercise.with { $0.id = "bench" }
        #expect(throws: WatchStoreError.malformedProto("exercise bench: kind 0")) {
            try Exercise(proto)
        }
    }

    @Test func templateItemsComeBackInPositionOrder() throws {
        let store = try database.open()
        let template = Template(Fixtures.template("push", exerciseIDs: ["bench", "row", "dips"]))
        let shuffled = Template(
            id: template.id,
            name: template.name,
            position: template.position,
            items: template.items.reversed(),
            archived: template.archived
        )
        try store.db.write { db in
            try Catalog.replaceAll(exercises: [], templates: [shuffled], in: db)
        }
        #expect(try store.templates() == [template])
    }
}
