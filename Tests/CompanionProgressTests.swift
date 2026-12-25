import Foundation

enum CompanionProgressTests {
    static func run() {
        let defaults = InMemoryDefaults()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dayOne = Date(timeIntervalSince1970: 1_767_225_600)
        let dayTwo = calendar.date(byAdding: .day, value: 1, to: dayOne)!
        let dayFour = calendar.date(byAdding: .day, value: 3, to: dayOne)!
        let store = CompanionStore(defaults: defaults, calendar: calendar)

        let firstPat = store.record(.pat, at: dayOne)
        expect(firstPat.isFirstCareToday, "first pat should count for daily care")
        expect(firstPat.after.completedCareCount == 1, "daily care should be 1/4")
        expect(firstPat.after.totalExperience == 5, "first daily action should include bonus")

        let secondPat = store.record(.pat, at: dayOne)
        expect(!secondPat.isFirstCareToday, "repeated pat must not duplicate daily care")
        expect(secondPat.after.completedCareCount == 1, "daily care must stay 1/4")
        expect(secondPat.after.totalExperience == 8, "repeated action should still award base XP")

        _ = store.record(.feed, at: dayOne)
        _ = store.record(.praise, at: dayOne)
        let firstCompletion = store.record(.fortune, at: dayOne)
        expect(firstCompletion.didCompleteDailyCare, "four unique care actions should complete the day")
        expect(firstCompletion.after.isDailyCareComplete, "daily care completion should persist")
        expect(firstCompletion.after.streak == 1, "first completed day should start streak")

        let nextMorning = store.snapshot(at: dayTwo)
        expect(nextMorning.completedCareCount == 0, "daily care should reset on a new day")
        expect(nextMorning.streak == 1, "streak should remain until the next completion")

        _ = store.record(.pat, at: dayTwo)
        _ = store.record(.feed, at: dayTwo)
        _ = store.record(.praise, at: dayTwo)
        let secondCompletion = store.record(.fortune, at: dayTwo)
        expect(secondCompletion.after.streak == 2, "consecutive completion should extend streak")

        _ = store.record(.pat, at: dayFour)
        _ = store.record(.feed, at: dayFour)
        _ = store.record(.praise, at: dayFour)
        let brokenStreak = store.record(.fortune, at: dayFour)
        expect(brokenStreak.after.streak == 1, "skipping a day should reset streak")

        let beforeWalkLevel = brokenStreak.after.level
        var latest = brokenStreak.after
        for _ in 0..<50 {
            latest = store.record(.walk, at: dayFour).after
        }
        expect(latest.level > beforeWalkLevel, "experience should unlock higher levels")
        expect(latest.levelProgress >= 0 && latest.levelProgress <= 1, "level progress must be bounded")

        let fortuneOne = CompanionDailyContent.fortune(for: dayOne, calendar: calendar)
        let fortuneAgain = CompanionDailyContent.fortune(for: dayOne, calendar: calendar)
        let fortuneNextDay = CompanionDailyContent.fortune(for: dayTwo, calendar: calendar)
        expect(fortuneOne == fortuneAgain, "fortune must be stable within one day")
        expect(fortuneOne != fortuneNextDay, "fortune should rotate on the next day")

        streakAcrossDays()
        streakAcrossTimeZones()
        brokenPreferences()
    }

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    @discardableResult
    private static func completeDay(_ store: CompanionStore, at date: Date) -> CompanionUpdate {
        for action in [CompanionAction.pat, .feed, .praise] { store.record(action, at: date) }
        return store.record(.fortune, at: date)
    }

    private static func streakAcrossDays() {
        let store = CompanionStore(defaults: InMemoryDefaults(), calendar: calendar("Asia/Shanghai"))
        completeDay(store, at: date("2026-12-24T23:50:00+08:00"))
        completeDay(store, at: date("2026-12-25T00:10:00+08:00"))
        expectEqual(store.snapshot(at: date("2026-12-25T09:00:00+08:00")).streak, 2, "Midnight starts a new day")
        expectEqual(store.snapshot(at: date("2026-12-26T23:59:00+08:00")).streak, 2, "There is still time today")
        expectEqual(store.snapshot(at: date("2026-12-27T00:01:00+08:00")).streak, 0, "A missed day must end the streak at once")
        expectEqual(completeDay(store, at: date("2026-12-27T10:00:00+08:00")).after.streak, 1, "A new streak starts at 1")
        expectEqual(completeDay(store, at: date("2026-12-27T11:00:00+08:00")).didCompleteDailyCare, false, "Once a day")
        // Clocks change on 2026-03-08 and 2026-11-01 in New York: days of 23 and 25 hours.
        let newYork = CompanionStore(defaults: InMemoryDefaults(), calendar: calendar("America/New_York"))
        completeDay(newYork, at: date("2026-03-07T23:30:00-05:00"))
        completeDay(newYork, at: date("2026-03-08T23:30:00-04:00"))
        expectEqual(completeDay(newYork, at: date("2026-03-09T00:15:00-04:00")).after.streak, 3, "A short day is a day")
    }

    private static func streakAcrossTimeZones() {
        let defaults = InMemoryDefaults()
        let shanghai = CompanionStore(defaults: defaults, calendar: calendar("Asia/Shanghai"))
        completeDay(shanghai, at: date("2026-12-24T09:00:00+08:00"))
        completeDay(shanghai, at: date("2026-12-25T09:00:00+08:00"))
        // Landing in New York makes it December 24 again.
        let newYork = CompanionStore(defaults: defaults, calendar: calendar("America/New_York"))
        let landed = newYork.snapshot(at: date("2026-12-24T23:00:00-05:00"))
        expectEqual(landed.streak, 2, "Flying west must keep the streak")
        expectEqual(
            completeDay(newYork, at: date("2026-12-24T23:10:00-05:00")).after.streak, 2, "A repeated day must not reset the streak"
        )
        expectEqual(completeDay(newYork, at: date("2026-12-25T20:00:00-05:00")).after.streak, 3, "The next day must count")
        // A clock that ran ahead and was corrected.
        completeDay(newYork, at: date("2031-01-01T12:00:00-05:00"))
        expectEqual(completeDay(newYork, at: date("2026-12-26T12:00:00-05:00")).after.streak, 1, "A corrected clock must not trap the streak")
        expectEqual(completeDay(newYork, at: date("2026-12-27T12:00:00-05:00")).after.streak, 2, "The streak must grow again")
    }

    private static func brokenPreferences() {
        let defaults = InMemoryDefaults()
        for value in [-50, Int.max, Int.min] {
            for key in ["companion.totalExperience", "companion.totalInteractions", "companion.streak"] {
                defaults.set(value, forKey: key)
            }
            defaults.set(["pat", "nonsense"], forKey: "companion.dailyCare")
            let store = CompanionStore(defaults: defaults, calendar: calendar("UTC"))
            let after = completeDay(store, at: date("2026-12-25T12:00:00Z")).after
            expect(after.experienceInLevel >= 0 && after.streak == 1 && (0...1).contains(after.levelProgress),
                "\(value) in the preferences must not crash or show nonsense")
            defaults.removeObject(forKey: "companion.lastCompletedDay")
            defaults.removeObject(forKey: "companion.dayStamp")
        }
    }
}
