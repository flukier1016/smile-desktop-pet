import AppKit
import QuartzCore

/// Records failed checks with their location and lets the run continue, so one
/// broken expectation does not hide the ones after it.
enum TestLog {
    private(set) static var checks = 0
    private(set) static var failures: [String] = []

    static func record(_ passed: Bool, _ message: String, _ file: StaticString, _ line: UInt) {
        checks += 1
        if !passed { failures.append("\(file):\(line): \(message)") }
    }
}

func expect(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String,
    file: StaticString = #fileID,
    line: UInt = #line
) {
    let passed = condition()
    TestLog.record(passed, passed ? "" : message(), file, line)
}

func expectEqual<Value: Equatable>(
    _ actual: @autoclosure () -> Value,
    _ expected: @autoclosure () -> Value,
    _ message: @autoclosure () -> String,
    file: StaticString = #fileID,
    line: UInt = #line
) {
    let (found, wanted) = (actual(), expected())
    TestLog.record(
        found == wanted,
        found == wanted ? "" : "\(message()): expected \(wanted), got \(found)",
        file, line
    )
}

/// Lets timers, main-queue blocks, and Core Animation callbacks run.
func pump(_ interval: TimeInterval = 0.03) {
    let deadline = Date().addingTimeInterval(interval)
    repeat {
        RunLoop.main.run(until: min(deadline, Date().addingTimeInterval(0.01)))
    } while Date() < deadline
    CATransaction.flush()
}

/// `UserDefaults(suiteName:)` leaves a plist in ~/Library/Preferences even after
/// its domain is removed, so tests keep their settings in memory.
final class InMemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    private func number(_ key: String) -> NSNumber? { values[key] as? NSNumber }

    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func bool(forKey key: String) -> Bool { number(key)?.boolValue ?? false }
    override func integer(forKey key: String) -> Int { number(key)?.intValue ?? 0 }
    override func double(forKey key: String) -> Double { number(key)?.doubleValue ?? 0 }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = NSNumber(value: value) }
    override func set(_ value: Int, forKey key: String) { values[key] = NSNumber(value: value) }
    override func set(_ value: Double, forKey key: String) { values[key] = NSNumber(value: value) }
    override func removeObject(forKey key: String) { values[key] = nil }
}
