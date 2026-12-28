public enum LiveContext {
    private static let key = "live"

    public static func setting(live: String?, in context: [String: Any]) -> [String: Any] {
        var context = context
        context[key] = live
        return context
    }

    public static func live(in context: [String: Any]) -> String? {
        context[key] as? String
    }
}
