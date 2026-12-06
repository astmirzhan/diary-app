import Foundation

public enum WeightInput {
    /// Parses a weight typed with "," or "." as decimal separator. Empty, invalid or out-of-range (20...400) input gives nil.
    public static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty, let value = Double(t), value.isFinite, (20...400).contains(value) else { return nil }
        return value
    }

    /// New stored weight for the typed text: empty clears it, valid replaces it,
    /// anything else keeps `current`.
    public static func apply(_ text: String, current: Double?) -> Double? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        return parse(text) ?? current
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
