import Foundation

public enum WeightInput {
    /// Parses a weight typed with "," or "." as decimal separator. Empty or invalid input gives nil.
    public static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty, let value = Double(t), value.isFinite, value > 0 else { return nil }
        return value
    }

    /// Text for the field: no grouping, up to 3 decimals, "." separator.
    public static func format(_ weight: Double?) -> String {
        guard let weight else { return "" }
        var s = String(format: "%.3f", weight)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
