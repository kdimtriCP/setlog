import Foundation
import SwiftProtobuf
import Testing
@testable import WTCore

struct WatchTimeTests {
    @Test func millisecondsSurviveDateWhereFloorLosesOne() {
        let first: Int64 = 2_153_443_261_430
        #expect(Int64(floor(1000 * Date(milliseconds: first).timeIntervalSince1970)) == first - 1)
        let lost = (first ..< first + 10000).filter { Date(milliseconds: $0).milliseconds != $0 }
        #expect(lost.isEmpty)
    }

    @Test func timestampRoundTripsAtMillisecondPrecision() {
        let timestamp = Google_Protobuf_Timestamp(seconds: 1_789_000_000, nanos: 123_000_000)
        #expect(Date(timestamp).timestamp == timestamp)
    }

    @Test func timestampBelowMillisecondIsTruncated() {
        let timestamp = Google_Protobuf_Timestamp(seconds: 0, nanos: 1_999_999)
        #expect(Date(timestamp).milliseconds == 1)
    }

    @Test func watchNowHasWholeMilliseconds() {
        let now = Date.watchNow()
        #expect(Date(milliseconds: now.milliseconds) == now)
    }
}
