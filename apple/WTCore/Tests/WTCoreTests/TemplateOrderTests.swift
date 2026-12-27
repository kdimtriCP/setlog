import Foundation
import Testing
@testable import WTCore
import WTProto

struct TemplateOrderTests {
    let database = TemporaryDatabase()

    private let template = Template(Fixtures.template("t", exerciseIDs: ["a", "b", "c", "d"]))

    private func order(_ template: Template) -> [String] {
        template.items.map(\.exerciseID)
    }

    @Test func moveDownAndUpRenumbers() {
        let down = TemplateOrder.moveItems(template, from: [0], to: 3)
        #expect(order(down) == ["b", "c", "a", "d"])
        #expect(down.items.map(\.position) == [1, 2, 3, 4])

        let up = TemplateOrder.moveItems(template, from: [3], to: 0)
        #expect(order(up) == ["d", "a", "b", "c"])
        #expect(up.items.map(\.position) == [1, 2, 3, 4])

        let toEnd = TemplateOrder.moveItems(template, from: [0, 2], to: 4)
        #expect(order(toEnd) == ["b", "d", "a", "c"])
    }

    @Test func moveKeepsItemFields() {
        var source = template
        source.items[0].sets = [TemplateSet(weightKg: 60, reps: 12)]
        source.items[0].supersetGroup = 2
        let moved = TemplateOrder.moveItems(source, from: [0], to: 2)
        #expect(moved.items[1].exerciseID == "a")
        #expect(moved.items[1].sets == [TemplateSet(weightKg: 60, reps: 12)])
        #expect(moved.items[1].supersetGroup == 2)
    }

    @Test func removeAndAppendRenumber() throws {
        let removed = TemplateOrder.removeItems(template, at: [1])
        #expect(order(removed) == ["a", "c", "d"])
        #expect(removed.items.map(\.position) == [1, 2, 3])

        let appended = try TemplateOrder.appendItem(removed, exercise: Exercise(Fixtures.exercise("e")), last: nil)
        #expect(order(appended) == ["a", "c", "d", "e"])
        #expect(appended.items.map(\.position) == [1, 2, 3, 4])
    }

    @Test func savedOrderReachesReplicaAndSnapshot() throws {
        let store = try database.openPhone()
        for id in ["a", "b", "c", "d"] {
            try store.saveExercise(Exercise(Fixtures.exercise(id)))
        }
        try store.saveTemplate(template)
        try store.saveTemplate(TemplateOrder.moveItems(template, from: [2], to: 0))
        #expect(try store.templates().first.map(order) == ["c", "a", "b", "d"])
        let snapshot = try store.forcedSnapshot()
        #expect(snapshot.templates.first?.items.map(\.exerciseID) == ["c", "a", "b", "d"])
        #expect(snapshot.templates.first?.items.map(\.position) == [1, 2, 3, 4])
    }

    @Test func moveTemplatesUpsertsOnlyShifted() throws {
        let store = try database.openPhone()
        for (index, id) in ["t1", "t2", "t3", "t4"].enumerated() {
            var template = Template(Fixtures.template(id, exerciseIDs: ["a"]))
            template.position = index + 1
            try store.saveTemplate(template)
        }
        var archived = Template(Fixtures.template("t0", exerciseIDs: ["a"]))
        archived.archived = true
        try store.saveTemplate(archived)
        let before = try store.outboxEvents().count

        try store.moveTemplates(from: [2], to: 0)

        let events = try store.outboxEvents().dropFirst(before)
        #expect(events.map(\.entityID) == ["t3", "t1", "t2"])
        #expect(try store.templates().filter { !$0.archived }.map(\.id) == ["t3", "t1", "t2", "t4"])
        #expect(try store.templates().filter { !$0.archived }.map(\.position) == [1, 2, 3, 4])
    }

    @Test func nextPositionFollowsMax() {
        #expect(TemplateOrder.nextPosition([]) == 1)
        var other = template
        other.position = 7
        #expect(TemplateOrder.nextPosition([template, other]) == 8)
    }
}
