import Foundation

public enum TrackerRange: Sendable {
    case week, month, year

    public var dayCount: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .year: return 365
        }
    }
}

public struct TrackerPoint: Equatable, Sendable {
    public let day: String
    public let weight: Double?
    public let mood: Int?

    public init(day: String, weight: Double?, mood: Int?) {
        self.day = day
        self.weight = weight
        self.mood = mood
    }
}

public enum TrackerSeries {
    private static func calendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar()
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    /// One point per calendar day ending on `day`; days without a Personal day note have nil values.
    public static func points(from notes: [Note], range: TrackerRange, endingOn day: String) -> [TrackerPoint] {
        let fmt = formatter()
        guard let end = fmt.date(from: day) else { return [] }
        var byDay: [String: Note] = [:]
        for note in notes where note.space == .personal && note.kind == .day {
            if let d = note.day { byDay[d] = note }
        }
        let cal = calendar()
        return (0..<range.dayCount).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: end) else { return nil }
            let key = fmt.string(from: date)
            return TrackerPoint(day: key, weight: byDay[key]?.weight, mood: byDay[key]?.mood)
        }
    }
}
