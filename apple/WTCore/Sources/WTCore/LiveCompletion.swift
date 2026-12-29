import Foundation

public struct LiveCompletion: Sendable, Equatable, Codable {
    private static let key = "complete"

    public let workoutID: String
    public let row: SetRowID
    public let entry: SetEntry

    public init(workoutID: String, row: SetRowID, entry: SetEntry) {
        self.workoutID = workoutID
        self.row = row
        self.entry = entry
    }

    public init?(message: [String: Any]) throws {
        guard let data = message[Self.key] as? Data else {
            return nil
        }
        self = try JSONDecoder().decode(Self.self, from: data)
    }

    public func message() throws -> [String: Any] {
        try [Self.key: JSONEncoder().encode(self)]
    }

    public func target(in tables: [SetTable], of workoutID: String?) -> (row: SetRow, table: SetTable)? {
        guard workoutID == self.workoutID,
              let table = tables.first(where: { $0.id == row.workoutExerciseID }),
              var target = table.rows.first(where: { $0.id == row }), target.done == nil
        else {
            return nil
        }
        target.entry = entry
        return (target, table)
    }
}
