import AppKit

enum AwarenessLifecycleTests {
    private static let unknownApp = ForegroundApp(name: "Example", bundleIdentifier: "com.example.app", processIdentifier: 7)
    private static let xcode = ForegroundApp(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", processIdentifier: 8)

    static func run() {
        requestsAndResults()
        timeAwayIsNotWork()
        resultsStayForAMoment()
        textInReadingOrder()
    }

    /// An engine with a clock and a person that the test controls.
    private final class Desk {
        let defaults = InMemoryDefaults()
        /// Nine in the morning, because the night has rules of its own.
        var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        var application: ForegroundApp?
        var idle: TimeInterval = 1
        var screen: AwarenessEngine.Recognition = ("", "")
        private(set) var durations: [TimeInterval] = []
        private(set) var scenes: [PetScene] = []
        private(set) var engine: AwarenessEngine!

        init(_ application: ForegroundApp, ocr: Bool = false) {
            self.application = application
            defaults.set(ocr, forKey: "screenOCREnabled")
            defaults.set(8, forKey: "ocrInterval")
            engine = AwarenessEngine(
                defaults: defaults, applicationProvider: { self.application }, permissionCheck: { true },
                idleTimeProvider: { self.idle }, recognizer: { _, done in done(self.screen) }, now: { self.time }
            )
            engine.onSnapshot = { snapshot, _ in self.durations.append(snapshot.activeDuration) }
            engine.onSceneChange = { scene, _ in self.scenes.append(scene) }
            engine.start()
            pump()
        }

        /// Lets time pass the way the engine sees it, one look every 15 seconds.
        func work(minutes: Double) {
            for _ in 0..<Int(minutes * 4) {
                time += 15
                engine.refreshNow()
            }
        }

        func wait(_ seconds: TimeInterval) {
            time += seconds
            engine.refreshNow()
            pump()
        }
    }

    private static func timeAwayIsNotWork() {
        let desk = Desk(xcode)
        desk.work(minutes: 74)
        expectEqual(desk.durations.last, 74 * 60, "Work must add up while the person is there")
        expectEqual(desk.scenes.last, .coding, "Not yet a long shift")
        desk.work(minutes: 1)
        expectEqual(desk.scenes.last, .jailWork, "75 minutes of coding is a long shift")

        desk.idle = 400
        desk.work(minutes: 60)
        expectEqual(desk.scenes.last, .away, "Lunch")
        desk.idle = 1
        desk.wait(15)
        expectEqual(desk.scenes.last, .coding, "Coming back from lunch must not count as more work")
        expect(desk.durations.last! <= 15, "The count must start again after a break")

        desk.work(minutes: 60)
        desk.wait(8 * 3600)
        expectEqual(desk.durations.last, 0, "A night asleep must not count as work")
        desk.application = unknownApp
        desk.wait(15)
        desk.application = xcode
        desk.wait(15)
        expectEqual(desk.durations.last, 0, "Another app must start the count again")
        desk.engine.stop()
    }

    private static func resultsStayForAMoment() {
        let desk = Desk(xcode, ocr: true)
        desk.screen = ("", "Build failed")
        desk.wait(9)
        expectEqual(desk.scenes.last, .debugging, "A failed build must be noticed")
        desk.screen = ("", "")
        desk.wait(9)
        expectEqual(desk.scenes.last, .debugging, "The pet must not flicker between scenes")
        desk.wait(9)
        expectEqual(desk.scenes.last, .coding, "The alarm must end")
        desk.screen = ("", "Build failed")
        desk.wait(9)
        desk.application = unknownApp
        desk.screen = ("", "")
        desk.wait(1)
        expectEqual(desk.scenes.last, .companion, "Leaving the app must end the alarm at once")
        desk.engine.stop()
    }

    private static func textInReadingOrder() {
        func item(_ text: String, x: CGFloat, y: CGFloat) -> (text: String, box: CGRect) {
            (text, CGRect(x: x, y: y, width: 0.2, height: 0.02))
        }
        expectEqual(AwarenessEngine.readingOrder([
            item("Build succeeded", x: 0.1, y: 0.10), item("5 passed", x: 0.6, y: 0.502),
            item("Build failed", x: 0.1, y: 0.90), item("1 failed", x: 0.1, y: 0.498)
        ]), "Build failed\n1 failed 5 passed\nBuild succeeded", "Rows from top to bottom, words from left to right")
        expectEqual(AwarenessEngine.readingOrder([]), "", "An empty window")
    }

    private static func requestsAndResults() {
        let defaults = InMemoryDefaults()
        defaults.set(true, forKey: "screenOCREnabled")
        var application: ForegroundApp? = unknownApp
        var permission = true
        var reads = 0
        var captures = 0
        var completions: [(AwarenessEngine.Recognition) -> Void] = []
        var snapshots: [AwarenessSnapshot] = []
        var scenes: [PetScene] = []
        let engine = AwarenessEngine(
            defaults: defaults,
            applicationProvider: { reads += 1; return application },
            permissionCheck: { permission }, idleTimeProvider: { 1 },
            recognizer: { _, completion in captures += 1; completions.append(completion) }
        )
        engine.onSnapshot = { snapshot, _ in snapshots.append(snapshot) }
        engine.onSceneChange = { scene, _ in scenes.append(scene) }
        engine.start()
        expect(captures == 1 && snapshots.count == 1, "App classification must not wait for OCR")
        expect(!snapshots.last!.usedOCR, "No OCR source may be claimed before a result")

        application = nil
        engine.refreshNow()
        expect(snapshots.last!.appName == "桌面", "App changes must remain responsive during OCR")
        application = unknownApp
        engine.refreshNow()
        expect(captures == 1, "App switches must not queue extra captures")
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(captures == 2 && !snapshots.last!.usedOCR, "An old app's text must be rejected")
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(snapshots.last!.usedOCR && scenes.last == .research, "Current OCR must be delivered")

        engine.setOCRInterval(8)
        engine.pause(for: 600)
        let pausedCount = snapshots.count
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(snapshots.count == pausedCount, "Pause must reject pending OCR")
        engine.resumeAutomatic()
        engine.preview(.meeting)
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(scenes.last == .meeting, "Pending OCR must not override manual preview")

        engine.resumeAutomatic()
        engine.setOCREnabled(false)
        let disabledOCRCount = snapshots.count
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(snapshots.count == disabledOCRCount + 1 && !snapshots.last!.usedOCR, "Turning OCR off must drop the pending result")
        engine.setOCREnabled(true)
        engine.setEnabled(false)
        let disabledCount = snapshots.count
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(snapshots.count == disabledCount, "Disabled awareness must reject pending OCR")

        engine.setEnabled(true)
        permission = false
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(!snapshots.last!.usedOCR && !engine.hasScreenCapturePermission,
            "Revoking permission must clear cached OCR and its source label")
        permission = true
        engine.refreshNow()
        engine.setSuspended(true)
        let suspendedReads = reads
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        engine.refreshNow()
        expect(reads == suspendedReads, "A hidden/locked pet must not read the foreground app")
        engine.setSuspended(false)
        expect(!completions.isEmpty, "Wake must resume awareness")
        engine.stop()
        let stoppedReads = reads
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(reads == stoppedReads, "Stopped awareness must ignore callbacks")
        engine.start()
        expect(!completions.isEmpty, "The engine must restart after stop")
        completions.removeFirst()(("Google Scholar", "research paper"))
        pump()
        expect(snapshots.last!.usedOCR, "OCR must work again after a restart")
        engine.stop()
    }
}
