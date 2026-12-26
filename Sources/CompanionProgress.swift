import Foundation

enum CompanionCareItem: String, CaseIterable, Hashable {
    case pat
    case feed
    case praise
    case fortune

    var title: String {
        switch self {
        case .pat: return "摸摸"
        case .feed: return "喂食"
        case .praise: return "夸夸"
        case .fortune: return "抽签"
        }
    }

    var emoji: String {
        switch self {
        case .pat: return "🫳"
        case .feed: return "🍪"
        case .praise: return "✨"
        case .fortune: return "🔮"
        }
    }
}

enum CompanionAction: String {
    case pat
    case poke
    case feed
    case praise
    case fortune
    case walk
    case celebrate

    var experience: Int {
        switch self {
        case .pat: return 3
        case .poke: return 1
        case .feed: return 5
        case .praise: return 4
        case .fortune: return 3
        case .walk: return 6
        case .celebrate: return 4
        }
    }

    var careItem: CompanionCareItem? {
        switch self {
        case .pat: return .pat
        case .feed: return .feed
        case .praise: return .praise
        case .fortune: return .fortune
        case .poke, .walk, .celebrate: return nil
        }
    }
}

struct CompanionSnapshot: Equatable {
    let totalExperience: Int
    let totalInteractions: Int
    let level: Int
    let levelTitle: String
    let levelProgress: Double
    let experienceInLevel: Int
    let experienceForNextLevel: Int?
    let completedCareItems: Set<CompanionCareItem>
    let careGoal: Int
    let streak: Int

    var completedCareCount: Int {
        completedCareItems.count
    }

    var isDailyCareComplete: Bool {
        completedCareCount >= careGoal
    }
}

struct CompanionUpdate {
    let action: CompanionAction
    let before: CompanionSnapshot
    let after: CompanionSnapshot
    let isFirstCareToday: Bool
    let didCompleteDailyCare: Bool
    let didLevelUp: Bool
}

final class CompanionStore {
    private enum Key {
        static let dayStamp = "companion.dayStamp"
        static let dailyCare = "companion.dailyCare"
        static let dailyAwarded = "companion.dailyAwarded"
        static let totalExperience = "companion.totalExperience"
        static let totalInteractions = "companion.totalInteractions"
        static let streak = "companion.streak"
        static let lastCompletedDay = "companion.lastCompletedDay"
        static let lastCompletedOffset = "companion.lastCompletedOffset"
    }

    private static let levelThresholds = [0, 40, 100, 180, 280]
    private static let levelTitles = [
        "初见搭子",
        "熟悉同桌",
        "默契拍档",
        "桌面知己",
        "灵魂工友"
    ]

    private let defaults: UserDefaults
    private let calendar: Calendar

    /// The pet runs for weeks, so the calendar has to follow a new time zone.
    init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.defaults = defaults
        self.calendar = calendar
        // Versions before 1.5.0 stored the exact time, which nobody needs to know.
        if let date = defaults.object(forKey: Key.lastCompletedDay) as? Date { saveCompletion(at: date) }
    }

    func snapshot(at date: Date = Date()) -> CompanionSnapshot {
        rollOverIfNeeded(at: date)
        return makeSnapshot(at: date)
    }

    @discardableResult
    func record(
        _ action: CompanionAction,
        at date: Date = Date()
    ) -> CompanionUpdate {
        rollOverIfNeeded(at: date)
        let before = makeSnapshot(at: date)
        var careItems = storedCareItems()
        let isFirstCare = action.careItem.map { !careItems.contains($0) } ?? false

        if let careItem = action.careItem {
            careItems.insert(careItem)
            defaults.set(careItems.map(\.rawValue).sorted(), forKey: Key.dailyCare)
        }

        var awardedExperience = action.experience
        if isFirstCare {
            awardedExperience += 2
        }

        let completedNow = careItems.count == CompanionCareItem.allCases.count
            && !defaults.bool(forKey: Key.dailyAwarded)
        if completedNow {
            awardedExperience += 20
            defaults.set(true, forKey: Key.dailyAwarded)
            updateStreak(at: date)
        }

        defaults.set(storedCount(Key.totalExperience) + awardedExperience, forKey: Key.totalExperience)
        defaults.set(storedCount(Key.totalInteractions) + 1, forKey: Key.totalInteractions)

        let after = makeSnapshot(at: date)
        return CompanionUpdate(
            action: action,
            before: before,
            after: after,
            isFirstCareToday: isFirstCare,
            didCompleteDailyCare: completedNow,
            didLevelUp: after.level > before.level
        )
    }

    private func rollOverIfNeeded(at date: Date) {
        let stamp = dayStamp(for: date)
        guard defaults.string(forKey: Key.dayStamp) != stamp else { return }
        defaults.set(stamp, forKey: Key.dayStamp)
        defaults.set([], forKey: Key.dailyCare)
        defaults.set(false, forKey: Key.dailyAwarded)
    }

    private func storedCareItems() -> Set<CompanionCareItem> {
        let values = defaults.stringArray(forKey: Key.dailyCare) ?? []
        return Set(values.compactMap(CompanionCareItem.init(rawValue:)))
    }

    /// Preferences can be edited by hand, and adding to an absurd number would crash.
    private func storedCount(_ key: String) -> Int {
        max(0, min(1_000_000_000, defaults.integer(forKey: key)))
    }

    private func makeSnapshot(at date: Date) -> CompanionSnapshot {
        let totalExperience = storedCount(Key.totalExperience)
        let levelIndex = Self.levelThresholds.lastIndex(where: {
            totalExperience >= $0
        }) ?? 0
        let isMaximumLevel = levelIndex == Self.levelThresholds.count - 1
        let currentThreshold = Self.levelThresholds[levelIndex]
        let nextThreshold = isMaximumLevel
            ? nil
            : Self.levelThresholds[levelIndex + 1]
        let progress: Double
        if let nextThreshold {
            progress = Double(totalExperience - currentThreshold)
                / Double(nextThreshold - currentThreshold)
        } else {
            progress = 1
        }

        return CompanionSnapshot(
            totalExperience: totalExperience,
            totalInteractions: storedCount(Key.totalInteractions),
            level: levelIndex + 1,
            levelTitle: Self.levelTitles[levelIndex],
            levelProgress: max(0, min(1, progress)),
            experienceInLevel: totalExperience - currentThreshold,
            experienceForNextLevel: nextThreshold.map { $0 - currentThreshold },
            completedCareItems: storedCareItems(),
            careGoal: CompanionCareItem.allCases.count,
            streak: currentStreak(at: date)
        )
    }

    /// Completing yesterday keeps the streak alive today; a missed day ends it.
    private func currentStreak(at date: Date) -> Int {
        guard let days = daysSinceCompletion(at: date), days <= 1 else { return 0 }
        return storedCount(Key.streak)
    }

    private func updateStreak(at date: Date) {
        // Flying west repeats a day and setting the clock back leaves the last day in
        // the future. Neither is a missed day, and neither is a new one.
        let isNewDay = daysSinceCompletion(at: date) ?? 1 >= 1
        defaults.set(max(1, currentStreak(at: date) + (isNewDay ? 1 : 0)), forKey: Key.streak)
        saveCompletion(at: date)
    }

    private func saveCompletion(at date: Date) {
        defaults.set(dayStamp(for: date), forKey: Key.lastCompletedDay)
        defaults.set(calendar.timeZone.secondsFromGMT(for: date), forKey: Key.lastCompletedOffset)
    }

    /// Counts calendar days, not hours: a day finished in Shanghai and the next one
    /// finished in New York are neighbors, although almost two days lie between them.
    private func daysSinceCompletion(at date: Date) -> Int? {
        guard let last = defaults.string(forKey: Key.lastCompletedDay).flatMap(Self.dayNumber),
              let today = Self.dayNumber(dayStamp(for: date)) else { return nil }
        // Flying east skips a day that nobody could have used. It was not missed if the
        // next day has not yet passed where the last one was finished. An offset that no
        // place on earth has is damaged, and `TimeZone` would crash on it.
        guard today - last > 1, let offset = defaults.object(forKey: Key.lastCompletedOffset) as? Int,
              (-50_400...50_400).contains(offset), let zone = TimeZone(secondsFromGMT: offset),
              let there = Self.dayNumber(dayStamp(for: date, in: zone)) else { return today - last }
        return max(1, min(today, there) - last)
    }

    private static func dayNumber(_ stamp: String) -> Int? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard parts.count == 3,
              let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        return Int((day.timeIntervalSince1970 / 86_400).rounded())
    }

    private func dayStamp(for date: Date, in zone: TimeZone? = nil) -> String {
        // The person's own calendar may count its years differently.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = zone ?? calendar.timeZone
        let components = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}

enum CompanionDailyContent {
    private static let fortunes = [
        "大吉 · 先做最难的五分钟，后面会越来越顺。",
        "小吉 · 今天的好运藏在一次勇敢发送里。",
        "元气 · 喝水、伸懒腰，然后漂亮地拿下一件事。",
        "灵感 · 先记下那个怪点子，它可能比想象中有用。",
        "稳稳 · 不追赶别人，按自己的节奏完成就很好。",
        "惊喜 · 一个小小的好消息正在向你靠近。",
        "清醒 · 收藏不等于购买，保存也不等于提交。",
        "顺利 · 今天适合把拖了很久的小事一口气清掉。"
    ]

    static func fortune(
        for date: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let seed = (components.year ?? 0) * 372
            + (components.month ?? 0) * 31
            + (components.day ?? 0)
        return fortunes[abs(seed) % fortunes.count]
    }
}
