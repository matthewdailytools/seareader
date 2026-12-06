import Foundation

#if os(macOS)
struct ReadingRound: Codable, Equatable, Identifiable {
    var id = UUID()
    var started: Date
    var finished: Date?
    var previousPosition: ReadingPosition?
    var previousFraction: Double?
    var previousLabel: String?
    var previousGenericWindowsPosition: WindowsReadingData.Position?
    var previousNativeWindowsPosition: WindowsReadingData.Position?
    var previousMappedAnchor: String?
    var previousViewport: FixedViewportAnchor?
}

#endif

struct ReadingGoalDay {
    let day: Date
    let seconds: Double
    let targetMinutes: Int
}

struct ReadingGoalStreak: Equatable {
    let current: Int
    let best: Int
}

struct ActiveReadingTimer {
    private let calendar: Calendar
    private var last: (uptime: Double, date: Date, target: Int)?
    private var lastInteraction: Double?

    init(calendar: Calendar = .current) { self.calendar = calendar }

    mutating func sample(active: Bool, target: Int, uptime: Double, date: Date) -> [ReadingGoalDay] {
        defer {
            last = active ? (uptime, date, target) : nil
            if !active { lastInteraction = nil }
        }
        guard let last, let lastInteraction else {
            if active { self.lastInteraction = uptime }
            return []
        }
        let elapsed = uptime - last.uptime
        let idleAllowance = 300 - (last.uptime - lastInteraction)
        guard elapsed > 0, elapsed <= 15.5, idleAllowance > 0,
              abs(date.timeIntervalSince(last.date) - elapsed) <= 2 else { return [] }
        let duration = min(elapsed, idleAllowance)
        let day = calendar.startOfDay(for: last.date)
        guard let tomorrow = calendar.dateInterval(of: .day, for: day)?.end else { return [] }
        let availableToday = max(0, tomorrow.timeIntervalSince(last.date))
        if duration <= availableToday {
            return [ReadingGoalDay(day: day, seconds: duration, targetMinutes: last.target)]
        }
        let spans = [
            ReadingGoalDay(day: day, seconds: availableToday, targetMinutes: last.target),
            ReadingGoalDay(day: tomorrow, seconds: duration - availableToday, targetMinutes: last.target)
        ]
        return spans.filter { $0.seconds > 0 }
    }

    mutating func markInteraction(uptime: Double, date: Date) -> [ReadingGoalDay] {
        guard let last, let lastInteraction else { return [] }
        defer { self.lastInteraction = uptime }
        guard uptime - lastInteraction >= 300 else { return [] }
        return sample(active: true, target: last.target, uptime: uptime, date: date)
    }
}
