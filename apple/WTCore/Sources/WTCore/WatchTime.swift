import Foundation
import SwiftProtobuf

extension Date {
    init(milliseconds: Int64) {
        self.init(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    var milliseconds: Int64 {
        Int64((timeIntervalSince1970 * 1000).rounded())
    }

    init(_ timestamp: Google_Protobuf_Timestamp) {
        self.init(milliseconds: timestamp.seconds * 1000 + Int64(timestamp.nanos / 1_000_000))
    }

    var timestamp: Google_Protobuf_Timestamp {
        let ms = milliseconds
        return Google_Protobuf_Timestamp(seconds: ms / 1000, nanos: Int32(ms % 1000) * 1_000_000)
    }

    static func watchNow() -> Date {
        Date(milliseconds: Date().milliseconds)
    }
}

extension Google_Protobuf_Timestamp {
    var nanoseconds: Int64 {
        seconds * 1_000_000_000 + Int64(nanos)
    }
}
