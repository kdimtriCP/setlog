import Foundation
import GRDB
import SwiftProtobuf
import Testing
@testable import WTCore
import WTProto

struct ConformanceTests {
    static let directory = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../Vectors")
        .standardized

    static let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))?
        .filter { $0.pathExtension == "json" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []

    @Test func vectorsArePresent() {
        #expect(Self.files.count >= 24)
    }

    @Test(arguments: files) func vector(_ file: URL) throws {
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let expected = try #require(root["expected"] as? [String: Any])
        #expect(root["name"] as? String == file.deletingPathExtension().lastPathComponent)

        let database = TemporaryDatabase()
        let store = try database.openPhone()
        let events: [Setlog_V1_Event] = try Self.list(root["events"])
        for event in events {
            try store.applyPulled([event], cursor: 0)
        }

        let actual = try store.db.read { db in
            try (
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM events"),
                Self.byID(Replica.exercises(in: db), \.id),
                Self.byID(Replica.templates(in: db), \.id),
                Self.byID(Replica.workouts(in: db), \.id),
                Self.byID(Replica.workoutExercises(in: db), \.id),
                Self.byID(Replica.sets(in: db), \.id),
                Replica.lastSets(in: db)
            )
        }
        #expect(actual.0 == expected["logEvents"] as? Int)
        #expect(try actual.1 == Self.list(expected["exercises"]))
        #expect(try actual.2 == Self.list(expected["templates"]))
        #expect(try actual.3 == Self.list(expected["workouts"]))
        #expect(try actual.4 == Self.list(expected["workoutExercises"]))
        #expect(try actual.5 == Self.list(expected["sets"]))
        #expect(try actual.6 == Self.list(expected["lastSets"]))
    }

    private static func list<M: SwiftProtobuf.Message>(_ value: Any?) throws -> [M] {
        try M.array(fromJSONUTF8Bytes: JSONSerialization.data(withJSONObject: value ?? []))
    }

    private static func byID<M>(_ items: [M], _ id: KeyPath<M, String>) -> [M] {
        items.sorted { $0[keyPath: id].utf8.lexicographicallyPrecedes($1[keyPath: id].utf8) }
    }
}
