import Foundation
import Testing
import WTCore

struct HeartRateTests {
    private let older = HeartRate(bpm: 110, at: Date(timeIntervalSince1970: 100))
    private let newer = HeartRate(bpm: 128, at: Date(timeIntervalSince1970: 105))

    @Test func latestIgnoresArrivalOrder() {
        #expect(HeartRate.latest(older, newer) == newer)
        #expect(HeartRate.latest(newer, older) == newer)
    }

    @Test func latestKeepsTheOnlySample() {
        #expect(HeartRate.latest(nil, older) == older)
        #expect(HeartRate.latest(older, nil) == older)
        #expect(HeartRate.latest(nil, nil) == nil)
    }

    @Test func staleOneMinuteAfterMeasurement() {
        #expect(older.staleAt == Date(timeIntervalSince1970: 160))
    }
}
