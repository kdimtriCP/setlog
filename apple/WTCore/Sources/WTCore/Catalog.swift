import Foundation
import GRDB
import WTProto

public enum ExerciseKind: Int, Sendable, CaseIterable, Codable {
    case weightReps = 1
    case bodyweightReps = 2
    case weightedBodyweight = 3
    case assistedBodyweight = 4
    case duration = 5
    case distanceDuration = 6
}

extension ExerciseKind: DatabaseValueConvertible {}

public struct Exercise: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var kind: ExerciseKind
    public var defaultRestSec: Int
    public var weightStepKg: Double
    public var notes: String
    public var archived: Bool

    public init(
        id: String,
        name: String,
        kind: ExerciseKind,
        defaultRestSec: Int,
        weightStepKg: Double,
        notes: String,
        archived: Bool
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.defaultRestSec = defaultRestSec
        self.weightStepKg = weightStepKg
        self.notes = notes
        self.archived = archived
    }
}

public struct TemplateSet: Sendable, Equatable {
    public var type: SetType
    public var weightKg: Double
    public var reps: Int
    public var durationSec: Int
    public var distanceM: Double

    public init(
        type: SetType = .normal,
        weightKg: Double = 0,
        reps: Int = 0,
        durationSec: Int = 0,
        distanceM: Double = 0
    ) {
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
        self.durationSec = durationSec
        self.distanceM = distanceM
    }

    public init(_ set: WorkoutSet, kind: ExerciseKind) {
        let fields = SetEntry.fields(for: kind)
        self.init(
            type: set.type,
            weightKg: fields.contains(.weight) ? set.weightKg : 0,
            reps: fields.contains(.reps) ? set.reps : 0,
            durationSec: fields.contains(.duration) ? set.durationSec : 0,
            distanceM: fields.contains(.distance) ? set.distanceM : 0
        )
    }

    public subscript(field: SetField) -> Double {
        get {
            switch field {
            case .weight: weightKg
            case .reps: Double(reps)
            case .duration: Double(durationSec)
            case .distance: distanceM
            }
        }
        set {
            switch field {
            case .weight: weightKg = newValue
            case .reps: reps = Int(newValue)
            case .duration: durationSec = Int(newValue)
            case .distance: distanceM = newValue
            }
        }
    }
}

public struct TemplateItem: Sendable, Equatable {
    public var exerciseID: String
    public var position: Int
    public var sets: [TemplateSet]
    public var restSec: Int
    public var supersetGroup: Int
    public var notes: String

    public var targetSets: Int {
        sets.count
    }

    public var targetReps: Int {
        (sets.first { $0.type == .normal } ?? sets.first)?.reps ?? 0
    }

    public init(
        exerciseID: String,
        position: Int,
        sets: [TemplateSet],
        restSec: Int,
        supersetGroup: Int,
        notes: String
    ) {
        self.exerciseID = exerciseID
        self.position = position
        self.sets = sets
        self.restSec = restSec
        self.supersetGroup = supersetGroup
        self.notes = notes
    }

    public init(
        exerciseID: String,
        position: Int,
        targetSets: Int,
        targetReps: Int,
        restSec: Int,
        supersetGroup: Int,
        notes: String
    ) {
        self.init(
            exerciseID: exerciseID,
            position: position,
            sets: Array(repeating: TemplateSet(reps: targetReps), count: max(targetSets, 0)),
            restSec: restSec,
            supersetGroup: supersetGroup,
            notes: notes
        )
    }
}

public struct Template: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var position: Int
    public var items: [TemplateItem]
    public var archived: Bool

    public init(id: String, name: String, position: Int, items: [TemplateItem], archived: Bool) {
        self.id = id
        self.name = name
        self.position = position
        self.items = items
        self.archived = archived
    }
}

public extension Exercise {
    init(_ proto: Setlog_V1_Exercise) throws {
        guard let kind = ExerciseKind(rawValue: proto.kind.rawValue) else {
            throw WatchStoreError.malformedProto("exercise \(proto.id): kind \(proto.kind.rawValue)")
        }
        self.init(
            id: proto.id,
            name: proto.name,
            kind: kind,
            defaultRestSec: Int(proto.defaultRestSec),
            weightStepKg: proto.weightStepKg,
            notes: proto.notes,
            archived: proto.archived
        )
    }

    var proto: Setlog_V1_Exercise {
        var proto = Setlog_V1_Exercise()
        proto.id = id
        proto.name = name
        proto.kind = Setlog_V1_ExerciseKind(rawValue: kind.rawValue)!
        proto.defaultRestSec = Int32(defaultRestSec)
        proto.weightStepKg = weightStepKg
        proto.notes = notes
        proto.archived = archived
        return proto
    }
}

public extension TemplateSet {
    init(_ proto: Setlog_V1_TemplateSet) {
        self.init(
            type: SetType(rawValue: proto.type.rawValue) ?? .normal,
            weightKg: proto.weightKg,
            reps: Int(proto.reps),
            durationSec: Int(proto.durationSec),
            distanceM: proto.distanceM
        )
    }

    var proto: Setlog_V1_TemplateSet {
        var proto = Setlog_V1_TemplateSet()
        proto.type = Setlog_V1_SetType(rawValue: type.rawValue)!
        proto.weightKg = weightKg
        proto.reps = Int32(reps)
        proto.durationSec = Int32(durationSec)
        proto.distanceM = distanceM
        return proto
    }
}

public extension TemplateItem {
    init(_ proto: Setlog_V1_TemplateItem) {
        self.init(
            exerciseID: proto.exerciseID,
            position: Int(proto.position),
            targetSets: Int(proto.targetSets),
            targetReps: Int(proto.targetReps),
            restSec: Int(proto.restSec),
            supersetGroup: Int(proto.supersetGroup),
            notes: proto.notes
        )
        if !proto.sets.isEmpty {
            sets = proto.sets.map { TemplateSet($0) }
        }
    }

    var proto: Setlog_V1_TemplateItem {
        var proto = Setlog_V1_TemplateItem()
        proto.exerciseID = exerciseID
        proto.position = Int32(position)
        proto.targetSets = Int32(targetSets)
        proto.targetReps = Int32(targetReps)
        proto.sets = sets.map(\.proto)
        proto.restSec = Int32(restSec)
        proto.supersetGroup = Int32(supersetGroup)
        proto.notes = notes
        return proto
    }
}

public extension Template {
    init(_ proto: Setlog_V1_Template) {
        self.init(
            id: proto.id,
            name: proto.name,
            position: Int(proto.position),
            items: proto.items.map { TemplateItem($0) },
            archived: proto.archived
        )
    }

    var proto: Setlog_V1_Template {
        var proto = Setlog_V1_Template()
        proto.id = id
        proto.name = name
        proto.position = Int32(position)
        proto.items = items.map(\.proto)
        proto.archived = archived
        return proto
    }
}

enum Catalog {
    static func replaceAll(exercises: [Exercise], templates: [Template], in db: Database) throws {
        try db.execute(sql: "DELETE FROM snapshot_templates")
        try db.execute(sql: "DELETE FROM snapshot_exercises")
        for exercise in exercises {
            try insert(exercise, in: db)
        }
        for template in templates {
            try db.execute(
                sql: "INSERT INTO snapshot_templates (id, name, position, archived) VALUES (?, ?, ?, ?)",
                arguments: [template.id, template.name, template.position, template.archived]
            )
            for item in template.items {
                try db.execute(
                    sql: """
                    INSERT INTO snapshot_template_items
                        (template_id, position, exercise_id, target_sets, target_reps, rest_sec, superset_group, notes, sets)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        template.id, item.position, item.exerciseID, item.targetSets,
                        item.targetReps, item.restSec, item.supersetGroup, item.notes,
                        Setlog_V1_TemplateItem.with { $0.sets = item.sets.map(\.proto) }.serializedData(),
                    ]
                )
            }
        }
    }

    static func insert(_ exercise: Exercise, in db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO snapshot_exercises (id, name, kind, default_rest_sec, weight_step_kg, notes, archived)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                exercise.id, exercise.name, exercise.kind, exercise.defaultRestSec,
                exercise.weightStepKg, exercise.notes, exercise.archived,
            ]
        )
    }

    static func exercises(in db: Database) throws -> [Exercise] {
        try Row.fetchAll(db, sql: "SELECT * FROM snapshot_exercises ORDER BY name").map { row in
            Exercise(
                id: row["id"],
                name: row["name"],
                kind: row["kind"],
                defaultRestSec: row["default_rest_sec"],
                weightStepKg: row["weight_step_kg"],
                notes: row["notes"],
                archived: row["archived"]
            )
        }
    }

    static func templates(in db: Database) throws -> [Template] {
        try Row.fetchAll(db, sql: "SELECT * FROM snapshot_templates ORDER BY position").map { row in
            try template(from: row, in: db)
        }
    }

    static func template(id: String, in db: Database) throws -> Template? {
        try Row.fetchOne(db, sql: "SELECT * FROM snapshot_templates WHERE id = ?", arguments: [id]).map { row in
            try template(from: row, in: db)
        }
    }

    private static func template(from row: Row, in db: Database) throws -> Template {
        let id: String = row["id"]
        let items = try Row.fetchAll(
            db,
            sql: "SELECT * FROM snapshot_template_items WHERE template_id = ? ORDER BY position",
            arguments: [id]
        ).map { item in
            var templateItem = TemplateItem(
                exerciseID: item["exercise_id"],
                position: item["position"],
                targetSets: item["target_sets"],
                targetReps: item["target_reps"],
                restSec: item["rest_sec"],
                supersetGroup: item["superset_group"],
                notes: item["notes"]
            )
            if let bytes: Data = item["sets"] {
                templateItem.sets = try Setlog_V1_TemplateItem(serializedBytes: bytes).sets.map { TemplateSet($0) }
            }
            return templateItem
        }
        return Template(id: id, name: row["name"], position: row["position"], items: items, archived: row["archived"])
    }
}
