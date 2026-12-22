import Foundation

public struct SnapshotFile: Sendable, Equatable {
    private static let coveredKey = "covered"

    public let data: Data
    public let covered: [String: Int64]

    init(data: Data, covered: [String: Int64]) {
        self.data = data
        self.covered = covered
    }

    public init(data: Data, metadata: [String: Any]?) {
        self.init(data: data, covered: metadata?[Self.coveredKey] as? [String: Int64] ?? [:])
    }

    public var metadata: [String: Any] {
        [Self.coveredKey: covered]
    }
}
