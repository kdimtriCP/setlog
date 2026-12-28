import Testing
@testable import WTCore

struct LiveContextTests {
    @Test func liveIsReadBack() {
        let context = LiveContext.setting(live: "w1", in: [:])
        #expect(LiveContext.live(in: context) == "w1")
    }

    @Test func emptyContextHasNoLive() {
        #expect(LiveContext.live(in: [:]) == nil)
    }

    @Test func clearingRemovesLive() {
        let context = LiveContext.setting(live: nil, in: LiveContext.setting(live: "w1", in: [:]))
        #expect(LiveContext.live(in: context) == nil)
        #expect(context.isEmpty)
    }

    @Test func otherKeysSurvive() {
        let started = LiveContext.setting(live: "w1", in: ["version": Int64(7)])
        let finished = LiveContext.setting(live: nil, in: started)
        #expect(started["version"] as? Int64 == 7)
        #expect(finished["version"] as? Int64 == 7)
    }
}
