import Foundation

public enum ExerciseSearch {
    public static func filter(_ exercises: [Exercise], query: String) -> [Exercise] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercises.filter { exercise in
            !exercise.archived && (query.isEmpty || exercise.name.localizedStandardContains(query))
        }
    }

    public static func archived(_ exercises: [Exercise], query: String) -> [Exercise] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercises.filter { exercise in
            exercise.archived && (query.isEmpty || exercise.name.localizedStandardContains(query))
        }
    }

    public static func canCreate(_ exercises: [Exercise], query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !query.isEmpty && !exercises.contains {
            !$0.archived &&
                $0.name.compare(query, options: [.caseInsensitive]) == .orderedSame
        }
    }
}
