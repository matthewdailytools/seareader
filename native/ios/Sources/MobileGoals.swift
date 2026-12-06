import SwiftUI

@MainActor
final class MobileGoals: ObservableObject {
    struct Day: Codable, Equatable {
        var milliseconds: Int64
        var targetMinutes: Int
    }

    private let defaults: UserDefaults
    private let calendar: Calendar
    @Published private(set) var days: [String: Day]
    @Published private(set) var daily: Int
    @Published private(set) var annual: Int
    @Published private(set) var enabled: Bool
    @Published private(set) var countPDF: Bool

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        self.calendar = gregorian
        days = defaults.data(forKey: "mobileReadingDays").flatMap { try? JSONDecoder().decode([String: Day].self, from: $0) } ?? [:]
        daily = (defaults.object(forKey: "mobileDailyGoal") as? Int).flatMap { (1...1440).contains($0) ? $0 : nil } ?? 20
        annual = (defaults.object(forKey: "mobileAnnualGoal") as? Int).flatMap { (1...9999).contains($0) ? $0 : nil } ?? 12
        enabled = defaults.object(forKey: "mobileReadingEnabled") as? Bool ?? true
        countPDF = defaults.object(forKey: "mobileReadingCountPDF") as? Bool ?? true
    }

    func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1, parts.month ?? 1, parts.day ?? 1)
    }

    func today(at date: Date = .now) -> Day {
        days[dayKey(date)] ?? Day(milliseconds: 0, targetMinutes: daily)
    }

    func completed(_ books: [MobileBook], at date: Date = .now) -> Int {
        completedBooks(books, at: date).count
    }

    func completedBooks(_ books: [MobileBook], at date: Date = .now) -> [MobileBook] {
        books.filter { book in
            book.finished.map { calendar.isDate($0, equalTo: date, toGranularity: .year) } ?? false
        }
    }

    func record(_ samples: [ReadingGoalDay]) {
        guard !samples.isEmpty else { return }
        var updated = days
        for sample in samples {
            let millis = Int64((sample.seconds * 1000).rounded())
            guard millis > 0 else { continue }
            let key = dayKey(sample.day)
            var day = updated[key] ?? Day(milliseconds: 0, targetMinutes: sample.targetMinutes)
            day.milliseconds = max(day.milliseconds, min(86_400_000, day.milliseconds + millis))
            updated[key] = day
        }
        days = updated
        saveDays()
    }

    func setDaily(_ value: Int, at date: Date = .now) {
        guard (1...1440).contains(value) else { return }
        daily = value
        defaults.set(value, forKey: "mobileDailyGoal")
        let key = dayKey(date)
        if days[key] != nil {
            days[key]?.targetMinutes = value
            saveDays()
        }
    }

    func setAnnual(_ value: Int) {
        guard (1...9999).contains(value) else { return }
        annual = value
        defaults.set(value, forKey: "mobileAnnualGoal")
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "mobileReadingEnabled")
    }

    func setCountPDF(_ value: Bool) {
        countPDF = value
        defaults.set(value, forKey: "mobileReadingCountPDF")
    }

    func exchangeDays() -> [WindowsReadingData.Day] {
        days.sorted { $0.key < $1.key }.compactMap { key, entry in
            guard let day = WindowsReadingData.dayNumber(forKey: key) else { return nil }
            return .init(dayNumber: day, milliseconds: entry.milliseconds, targetMinutes: entry.targetMinutes)
        }
    }

    func exchangePreferences() throws -> String {
        let values: [String: Any] = ["dailyMinutes": daily, "annualBooks": annual,
                                     "enabled": enabled, "includePdf": countPDF]
        let data = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    func applyExchange(days incoming: [WindowsReadingData.Day], preferences: String?) {
        var updated = days
        for entry in incoming {
            let key = WindowsReadingData.dayKey(entry.dayNumber)
            if updated[key] == nil {
                updated[key] = Day(milliseconds: entry.milliseconds, targetMinutes: entry.targetMinutes)
            }
        }
        if updated != days { days = updated; saveDays() }
        guard let preferences, WindowsReadingData.preferenceValueSupported("reading-goals", preferences),
              let settings = WindowsReadingData.preferenceObject(preferences) else { return }
        if defaults.object(forKey: "mobileDailyGoal") == nil, let value = settings["dailyMinutes"] as? Int {
            daily = value
            defaults.set(value, forKey: "mobileDailyGoal")
        }
        if defaults.object(forKey: "mobileAnnualGoal") == nil, let value = settings["annualBooks"] as? Int { setAnnual(value) }
        if defaults.object(forKey: "mobileReadingEnabled") == nil, let value = settings["enabled"] as? Bool { setEnabled(value) }
        if defaults.object(forKey: "mobileReadingCountPDF") == nil, let value = settings["includePdf"] as? Bool { setCountPDF(value) }
    }

    private func saveDays() {
        if let data = try? JSONEncoder().encode(days) { defaults.set(data, forKey: "mobileReadingDays") }
    }
}

struct MobileGoalsView: View {
    @EnvironmentObject private var goals: MobileGoals
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.locale) private var locale
    @State private var showingAllFinished = false
    let editFinishedDate: (MobileBook) -> Void

    var body: some View {
        let finished = goals.completedBooks(library.books).sorted {
            ($0.finished ?? .distantPast, $0.id) > ($1.finished ?? .distantPast, $1.id)
        }
        Form {
            Section("目标") {
                Stepper("每日 \(goals.daily) 分钟", value: Binding(get: { goals.daily }, set: { goals.setDaily($0) }), in: 1...1440)
                Stepper("年度 \(goals.annual) 本", value: Binding(get: { goals.annual }, set: { goals.setAnnual($0) }), in: 1...9999)
                Toggle("统计阅读时长", isOn: Binding(get: { goals.enabled }, set: goals.setEnabled))
                Toggle("计入 PDF 阅读", isOn: Binding(get: { goals.countPDF }, set: goals.setCountPDF))
            }
            Section("最近阅读时长") {
                ForEach(goals.days.keys.sorted(by: >).prefix(7), id: \.self) { key in
                    if let day = goals.days[key] {
                        LabeledContent {
                            Text("\(day.milliseconds / 60_000)／\(day.targetMinutes) 分钟")
                        } label: {
                            Text(historyDate(key))
                        }
                    }
                }
                if goals.days.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
            }
            Section("今年读完的书") {
                ProgressView(value: Double(min(finished.count, goals.annual)), total: Double(goals.annual)) {
                    Text("今年已读完 \(finished.count)／\(goals.annual) 本")
                }
                if finished.isEmpty {
                    Text("今年暂无已读完的书").foregroundStyle(.secondary)
                }
                ForEach(showingAllFinished ? finished : Array(finished.prefix(5))) { book in
                    if let date = book.finished {
                        Button {
                            editFinishedDate(book)
                        } label: {
                            LabeledContent(book.title, value: date.formatted(date: .abbreviated, time: .omitted))
                        }
                        .accessibilityHint("修改完成日期")
                    }
                }
                if finished.count > 5 {
                    Button(showingAllFinished ? LocalizedStringKey("收起书目") : LocalizedStringKey("显示全部书目")) {
                        showingAllFinished.toggle()
                    }
                }
            }
        }.navigationTitle("阅读目标")
    }

    private func historyDate(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return key }
        formatter.locale = locale
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }
}
