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

/// Lets timers, main-queue blocks, and Core Animation callbacks run for a while.
/// Everything queued before the call has run when it returns, however slow the Mac.
func pump(_ interval: TimeInterval = 0.03) {
    var drained = false
    DispatchQueue.main.async { drained = true }
    let deadline = Date().addingTimeInterval(interval)
    let giveUp = Date().addingTimeInterval(interval + 10)
    repeat {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    } while (!drained || Date() < deadline) && Date() < giveUp
    if !drained { expect(false, "The main queue is stuck") }
    CATransaction.flush()
}

/// Waits for something that takes a moment. Slow machines get more time; a failure
/// still ends after ten seconds.
func expectSoon(
    _ condition: () -> Bool,
    _ message: @autoclosure () -> String,
    file: StaticString = #fileID,
    line: UInt = #line
) {
    let giveUp = Date().addingTimeInterval(10)
    while !condition() && Date() < giveUp { pump(0.01) }
    expect(condition(), message(), file: file, line: line)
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
