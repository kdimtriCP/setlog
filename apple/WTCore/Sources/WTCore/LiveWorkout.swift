import Foundation
import WTProto

public struct LiveRow: Sendable, Equatable, Codable {
    public let position: Int
    public let entry: SetEntry
    public let done: Bool
    public let previous: SetEntry?
}

public struct LiveExercise: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let kind: ExerciseKind
    public let weightStepKg: Double
    public let rows: [LiveRow]

    public var done: Int {
        rows.count(where: \.done)
    }
}

public struct LiveWorkout: Sendable, Equatable {
    public let workout: Workout
    public let exercises: [LiveExercise]
    public let next: SetRowID?
    public let restEnd: Date?

    public init(_ workout: Workout, tables: [SetTable], next: SetRowID?, restEnd: Date?) {
        self.workout = workout
        self.next = next
        self.restEnd = restEnd
        exercises = tables.map { table in
            LiveExercise(
                id: table.id,
                name: table.exercise?.name ?? "Упражнение?",
                kind: table.kind,
                weightStepKg: SetEntry.weightStep(table.exercise),
                rows: table.rows.map { row in
                    LiveRow(
                        position: row.id.position,
                        entry: row.entry,
                        done: row.done != nil,
                        previous: row.previous.map { SetEntry(editing: $0) }
                    )
                }
            )
        }
    }

    public var current: (exercise: LiveExercise, row: LiveRow)? {
        guard let next, let exercise = exercises.first(where: { $0.id == next.workoutExerciseID }),
              let row = exercise.rows.first(where: { $0.position == next.position })
        else {
            return nil
        }
        return (exercise, row)
    }
}

extension LiveWorkout: Codable {
    private enum CodingKeys: CodingKey {
        case workout, exercises, next, restEnd
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        workout = try Workout(Setlog_V1_Workout(serializedBytes: values.decode(Data.self, forKey: .workout)))
        exercises = try values.decode([LiveExercise].self, forKey: .exercises)
        next = try values.decodeIfPresent(SetRowID.self, forKey: .next)
        restEnd = try values.decodeIfPresent(Date.self, forKey: .restEnd)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(workout.proto.serializedData(), forKey: .workout)
        try values.encode(exercises, forKey: .exercises)
        try values.encodeIfPresent(next, forKey: .next)
        try values.encodeIfPresent(restEnd, forKey: .restEnd)
    }
}
