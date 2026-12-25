import AppKit

/// Usage: PetTests <pet.png> [directory for rendered scenes]
///
/// Every suite runs without showing a window, asking for a permission, or
/// touching the preferences of an installed copy.
@main
enum TestMain {
    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count > 1, let sprite = NSImage(contentsOfFile: arguments[1]) else {
            fputs("Usage: PetTests <pet.png> [directory for rendered scenes]\n", stderr)
            exit(64)
        }
        let renderDirectory = arguments.count > 2
            ? URL(fileURLWithPath: arguments[2], isDirectory: true)
            : nil
        _ = NSApplication.shared

        let suites: [(name: String, run: () -> Void)] = [
            ("Awareness classifier", AwarenessClassifierTests.run),
            ("Awareness lifecycle", AwarenessLifecycleTests.run),
            ("OCR scan state", OCRScanStateTests.run),
            ("Window reader", WindowReaderTests.run),
            ("Companion progress", CompanionProgressTests.run),
            ("Pet rendering", { PetRenderingTests.run(sprite: sprite, renderDirectory: renderDirectory) }),
            ("Pet controller", { PetControllerTests.run(sprite: sprite) }),
            ("Pet behavior", { PetBehaviorTests.run(sprite: sprite) }),
            ("Control center", ControlCenterTests.run),
            ("Codex skin", CodexSkinTests.run)
        ]
        for suite in suites {
            let (checks, failures) = (TestLog.checks, TestLog.failures.count)
            autoreleasepool(invoking: suite.run)
            let failed = TestLog.failures.count - failures
            print("\(suite.name): \(TestLog.checks - checks) checks, \(failed) failed")
        }
        for failure in TestLog.failures { fputs("FAIL: \(failure)\n", stderr) }
        print("Total: \(TestLog.checks) checks, \(TestLog.failures.count) failed")
        exit(TestLog.failures.isEmpty ? 0 : 1)
    }
}
