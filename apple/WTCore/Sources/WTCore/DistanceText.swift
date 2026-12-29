import Foundation

public enum DistanceText {
    public static func format(_ meters: Double) -> String {
        "\((meters / 1000).formatted(.number.precision(.fractionLength(2)))) км"
    }

    public static func meters(_ kilometers: String) -> Double? {
        let text = kilometers.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), value.isFinite, value >= 0 else {
            return nil
        }
        return value * 1000
    }
}
