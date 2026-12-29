import Testing
@testable import WTCore

struct ActivityKindTests {
    @Test func defaultOrder() {
        #expect(ActivityKind.ordered(recent: []) == [
            .running, .walking, .yoga, .meditation, .hiking, .cycling,
            .stretching, .pilates, .swimming, .hiit, .dance, .other,
        ])
    }

    @Test func recentGoFirstOnceAndWithoutStrength() {
        let ordered = ActivityKind.ordered(recent: [.yoga, .strength, .dance, .yoga])
        #expect(ordered.prefix(4) == [.yoga, .dance, .running, .walking])
        #expect(ordered.count == 12)
        #expect(Set(ordered).count == 12)
    }

    @Test func distance() {
        #expect(ActivityKind.allCases.filter(\.measuresDistance) == [.running, .walking, .hiking, .cycling])
        #expect(ActivityKind.allCases.filter(\.editsDistance) == [.running, .walking, .hiking, .cycling, .swimming])
    }
}
