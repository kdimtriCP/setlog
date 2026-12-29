import Foundation
import Testing
@testable import WTCore

struct DistanceTextTests {
    @Test func formatsKilometersWithTwoDigits() {
        let separator = Locale.current.decimalSeparator ?? "."
        #expect(DistanceText.format(6200) == "6\(separator)20 км")
        #expect(DistanceText.format(3424) == "3\(separator)42 км")
    }

    @Test(arguments: [("6,2", 6200.0), ("6.25", 6250), (" 1 ", 1000), ("0", 0)])
    func parses(text: String, meters: Double) {
        #expect(DistanceText.meters(text) == meters)
    }

    @Test(arguments: ["", "abc", "-1", "inf"])
    func rejects(text: String) {
        #expect(DistanceText.meters(text) == nil)
    }
}
