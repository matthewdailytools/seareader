import SwiftUI

@MainActor
final class MobileGoals: ObservableObject {
    struct Day: Codable, Equatable {
        var milliseconds: Int64
        var targetMinutes: Int

        var secondsUnderOneMinute: Int64? {
            (1_000..<60_000).contains(milliseconds) ? milliseconds / 1_000 : nil
        }
        var reached: Bool { milliseconds >= Int64(targetMinutes) * 60_000 }
        var progress: Double { min(1, Double(milliseconds) / Double(max(1, targetMinutes) * 60_000)) }
    }

    struct Weekday: Identifiable {
        let id: String
        let date: Date
        let value: Day
        let isToday: Bool
    }

    struct HistoryEntry: Identifiable {
        let id: String
        let value: Day

        func dateLabel(locale: Locale) -> String {
            // Stored keys represent calendar dates, not timestamps in the reader's current zone.
            let parts = id.split(separator: "-").compactMap { Int($0) }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { return id }
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                                   calendar: calendar, timeZone: calendar.timeZone))
        }
    }

    private let defaults: UserDefaults
    @Published private(set) var calendar: Calendar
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
        daily = (defaults.object(forKey: "mobileDailyGoal") as? Int).flatMap { ReadingTarget.daily.range.contains($0) ? $0 : nil } ?? 20
        annual = (defaults.object(forKey: "mobileAnnualGoal") as? Int).flatMap { ReadingTarget.annual.range.contains($0) ? $0 : nil } ?? 12
        enabled = defaults.object(forKey: "mobileReadingEnabled") as? Bool ?? true
        countPDF = defaults.object(forKey: "mobileReadingCountPDF") as? Bool ?? true
    }

    func refreshLocalCalendar(in zone: TimeZone = .current) {
        // Publish even in the same zone: a new day can begin while the goals sheet is open.
        calendar.timeZone = zone
    }

    func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1, parts.month ?? 1, parts.day ?? 1)
    }

    func today(at date: Date = .now) -> Day {
        // An imported record can have a different target from the reader's current settings.
        Day(milliseconds: days[dayKey(date)]?.milliseconds ?? 0, targetMinutes: daily)
    }

    func week(ending date: Date = .now) -> [Weekday] {
        let start = calendar.startOfDay(for: date)
        return (-6...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let key = dayKey(day)
            let value = offset == 0 ? today(at: day) : days[key] ?? Day(milliseconds: 0, targetMinutes: daily)
            return Weekday(id: key, date: day, value: value, isToday: offset == 0)
        }
    }

    func earlierHistory(before first: Weekday) -> [HistoryEntry] {
        days.compactMap { key, day -> HistoryEntry? in
            guard key < first.id, day.milliseconds > 0 else { return nil }
            return HistoryEntry(id: key, value: day)
        }.sorted { $0.id > $1.id }
    }

    func streak(ending date: Date = .now) -> ReadingGoalStreak {
        let key = dayKey(date)
        let currentDay = today(at: date)
        // Count consecutive civil dates, including across DST and year boundaries.
        let reached = days.compactMap { day, value -> Int? in
            guard day <= key, (day == key ? currentDay : value).reached else { return nil }
            return WindowsReadingData.dayNumber(forKey: day)
        }.sorted()
        var current = 0, best = 0
        var previous: Int?
        for day in reached {
            current = previous == day - 1 ? current + 1 : 1
            best = max(best, current)
            previous = day
        }
        if let previous, let end = WindowsReadingData.dayNumber(forKey: key), end - previous > 1 {
            current = 0
        }
        return ReadingGoalStreak(current: current, best: best)
    }

    func completed(_ books: [MobileBook], at date: Date = .now) -> Int {
        completedBooks(books, at: date).count
    }

    func completedBooks(_ books: [MobileBook], at date: Date = .now) -> [MobileBook] {
        guard let start = calendar.dateInterval(of: .year, for: date)?.start,
              let end = calendar.dateInterval(of: .day, for: date)?.end else { return [] }
        return books.filter { book in
            book.finished.map { start <= $0 && $0 < end } ?? false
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
        guard value != daily, ReadingTarget.daily.range.contains(value) else { return }
        daily = value
        defaults.set(value, forKey: "mobileDailyGoal")
        let key = dayKey(date)
        if days[key] != nil {
            days[key]?.targetMinutes = value
            saveDays()
        }
    }

    func setAnnual(_ value: Int) {
        guard ReadingTarget.annual.range.contains(value) else { return }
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

enum ReadingTarget: String, Identifiable {
    case daily, annual

    var id: String { rawValue }
    var range: ClosedRange<Int> { self == .daily ? 1...1440 : 1...9999 }
    var title: LocalizedStringKey { self == .daily ? "每日阅读分钟数" : "年度阅读本数" }

    func parse(_ text: String) -> Int? {
        guard let digits = decimalInputDigits(text), let value = Int(digits), range.contains(value) else { return nil }
        return value
    }
}

private struct TargetEditor: View {
    let target: ReadingTarget
    @Binding var value: Int
    @State private var draft: String
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(target: ReadingTarget, value: Binding<Int>) {
        self.target = target
        _value = value
        _draft = State(initialValue: String(value.wrappedValue))
    }

    private func save() {
        guard let number = target.parse(draft) else { return }
        value = number
        close()
    }

    private func close() {
        focused = false
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField(target.title, text: $draft)
                            .accessibilityIdentifier("goal-input")
                            .keyboardType(.numberPad)
                            .focused($focused)
                            .onSubmit(save)
                        if !draft.isEmpty {
                            Button {
                                draft = ""
                                focused = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("清除")
                            .accessibilityIdentifier("goal-clear")
                            .buttonStyle(.borderless)
                        }
                    }
                } footer: {
                    Text("请输入 1 至 \(target.range.upperBound) 之间的整数。")
                        .foregroundStyle(target.parse(draft) == nil && !draft.isEmpty ? Color.red : Color.secondary)
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消", action: close) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(target.parse(draft) == nil)
                }
            }
        }
    }
}

struct MobileGoalsView: View {
    @EnvironmentObject private var goals: MobileGoals
    @EnvironmentObject private var library: MobileLibrary
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing: ReadingTarget?
    @State private var showingEarlier = false
    @State private var showingAllFinished = false
    let editFinishedDate: (MobileBook) -> Void

    var body: some View {
        let now = Date.now
        let streak = goals.streak(ending: now)
        let week = goals.week(ending: now)
        let earlier = week.first.map { goals.earlierHistory(before: $0) } ?? []
        let finished = goals.completedBooks(library.books, at: now).sorted {
            ($0.finished ?? .distantPast, $0.id) > ($1.finished ?? .distantPast, $1.id)
        }
        Form {
            Section("目标") {
                targetRow(.daily, label: "每日 \(goals.daily) 分钟")
                targetRow(.annual, label: "年度 \(goals.annual) 本")
                Toggle("统计阅读时长", isOn: Binding(get: { goals.enabled }, set: goals.setEnabled))
                Toggle("计入 PDF 阅读", isOn: Binding(get: { goals.countPDF }, set: goals.setCountPDF))
            }
            Section {
                LabeledContent("当前连续达标天数", value: streak.current, format: .number)
                    .accessibilityIdentifier("goals-current-streak")
                LabeledContent("最长连续达标天数", value: streak.best, format: .number)
                    .accessibilityIdentifier("goals-best-streak")
            }
            Section("最近七天") {
                ForEach(week.reversed()) { entry in
                    historyRow(entry.id, day: entry.value, label: entry.isToday ? Text("今天").bold()
                        : Text(entry.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                }
            }
            if !earlier.isEmpty {
                Section {
                    DisclosureGroup("更早的阅读记录", isExpanded: $showingEarlier) {
                        if showingEarlier {
                            ForEach(earlier) { entry in
                                historyRow(entry.id, day: entry.value, label: Text(verbatim: entry.dateLabel(locale: locale)))
                            }
                        }
                    }
                }
            }
            Section("今年读完的书") {
                ProgressView(value: Double(min(finished.count, goals.annual)), total: Double(goals.annual)) {
                    Text("今年已读完 \(finished.count)／\(goals.annual) 本")
                }
                .accessibilityIdentifier("goals-annual-progress")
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
        }
        .navigationTitle("阅读目标")
        .sheet(item: $editing) { target in
            TargetEditor(target: target, value: binding(for: target))
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        }
    }

    private func binding(for target: ReadingTarget) -> Binding<Int> {
        switch target {
        case .daily: Binding(get: { goals.daily }, set: { goals.setDaily($0) })
        case .annual: Binding(get: { goals.annual }, set: goals.setAnnual)
        }
    }

    private func targetRow(_ target: ReadingTarget, label: LocalizedStringKey) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button { editing = target } label: {
                HStack {
                    Text(label).multilineTextAlignment(.leading)
                    Image(systemName: "pencil").imageScale(.small).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("goal-edit-" + target.id)
            .accessibilityHint("输入目标数值")
            Stepper(label, value: binding(for: target), in: target.range)
                .labelsHidden()
                .fixedSize()
        }
    }

    private func historyRow(_ id: String, day: MobileGoals.Day, label: Text) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                if let seconds = day.secondsUnderOneMinute {
                    Text("\(seconds) 秒／\(day.targetMinutes) 分钟")
                } else {
                    Text("\(day.milliseconds / 60_000)／\(day.targetMinutes) 分钟")
                }
            } label: {
                HStack {
                    label
                    if day.reached {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            .accessibilityLabel("已达标")
                    }
                }
            }
            ProgressView(value: day.progress).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goals-day-\(id)")
    }
}
