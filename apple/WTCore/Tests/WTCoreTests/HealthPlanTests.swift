import Testing
import WTCore

struct HealthPlanTests {
    @Test(arguments: [
        (nil, nil, HealthPlan.none),
        (nil, "a", .discard),
        ("a", nil, .start),
        ("a", "a", .keep),
        ("a", "b", .replace),
    ] as [(String?, String?, HealthPlan)])
    func reconcile(live: String?, session: String?, plan: HealthPlan) {
        #expect(HealthPlan.reconcile(live: live, session: session) == plan)
    }
}
