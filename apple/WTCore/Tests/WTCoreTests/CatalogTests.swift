import Foundation
import GRDB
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

    @Test func templateSetsRoundTripAndFeedWatchTargets() {
        let item = TemplateItem(
            exerciseID: "bench",
            position: 1,
            sets: [
                TemplateSet(type: .warmup, weightKg: 40, reps: 12),
                TemplateSet(weightKg: 62.5, reps: 8),
                TemplateSet(type: .failure, durationSec: 600, distanceM: 2000.5),
            ],
            restSec: 0,
            supersetGroup: 0,
            notes: ""
        )
        #expect(item.proto.targetSets == 3)
        #expect(item.proto.targetReps == 8)
        #expect(TemplateItem(item.proto) == item)
    }

    @Test func itemWithoutSetsExpandsTargets() {
        let old = Setlog_V1_TemplateItem.with {
            $0.exerciseID = "bench"
            $0.targetSets = 3
            $0.targetReps = 8
        }
        #expect(TemplateItem(old).sets == Array(repeating: TemplateSet(reps: 8), count: 3))
        #expect(TemplateItem(Setlog_V1_TemplateItem()).sets.isEmpty)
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

    @Test func watchKeepsTemplateSets() throws {
        let store = try database.open()
        var template = Template(Fixtures.template("push", exerciseIDs: ["bench"]))
        template.items[0].sets = [
            TemplateSet(type: .warmup, weightKg: 32, reps: 10),
            TemplateSet(weightKg: 34.5, reps: 8),
            TemplateSet(durationSec: 600, distanceM: 2000),
        ]
        try store.db.write { db in try Catalog.replaceAll(exercises: [], templates: [template], in: db) }
        #expect(try store.templates() == [template])
        #expect(try store.template(id: "push") == template)
    }

    @Test func itemsStoredBeforeSetsKeepTargets() throws {
        let queue = try DatabaseQueue(path: database.path.path)
        try WatchDatabase.migrator.migrate(queue, upTo: "v1")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO snapshot_templates (id, name, position, archived) VALUES ('t', 'T', 1, 0)")
            try db.execute(sql: """
            INSERT INTO snapshot_template_items
                (template_id, position, exercise_id, target_sets, target_reps, rest_sec, superset_group, notes)
            VALUES ('t', 1, 'bench', 3, 8, 0, 0, '')
            """)
        }
        try queue.close()
        let sets = try database.open().templates().first?.items.first?.sets
        #expect(sets == Array(repeating: TemplateSet(reps: 8), count: 3))
    }
}
