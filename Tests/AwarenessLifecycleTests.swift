import AppKit

enum AwarenessLifecycleTests {
    private static func app(_ name: String, _ bundle: String, _ pid: pid_t) -> ForegroundApp {
        ForegroundApp(name: name, bundleIdentifier: bundle, processIdentifier: pid)
    }
    private static let unknownApp = app("Example", "com.example.app", 7)
    private static let xcode = app("Xcode", "com.apple.dt.Xcode", 8)
    private static let terminal = app("终端", "com.apple.Terminal", 9)
    private static let safari = app("Safari浏览器", "com.apple.Safari", 10)
    private static let wechat = app("微信", "com.tencent.xinWeChat", 11)
    private static let music = app("音乐", "com.apple.Music", 12)
    private static let word = app("Microsoft Word", "com.microsoft.Word", 13)
    private static let zoom = app("zoom.us", "us.zoom.xos", 14)
    private static let keynote = app("Keynote讲演", "com.apple.Keynote", 15)

    static func run() {
        requestsAndResults()
        workIsOneStretch()
        resultsStayForAMoment()
        onlyLooksWhereItHelps()
        keepsTheInterval()
        forgetsWhatItRead()
        pausesAndPreviews()
        lostCaptures()
        callsGoOnBehindTheSlides()
        looksByItself()
        overlooksItsOwnWindows()
    }

    /// An engine with a clock and a person that the test controls.
    private final class Desk {
        let defaults = InMemoryDefaults()
        /// Nine in the morning, because the night has rules of its own.
        var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        var application: ForegroundApp?
        var idle: TimeInterval = 1
        var lowPower = false
        var answers = true
        var screen = WindowReading()
        private var pending: ((WindowReading) -> Void)?
        private(set) var looks: [(evidence: WindowEvidence, pid: pid_t)] = []
        private(set) var durations: [TimeInterval] = []
        private(set) var snapshots: [AwarenessSnapshot] = []
        private(set) var scenes: [PetScene] = []
        private(set) var engine: AwarenessEngine!

        init(_ application: ForegroundApp, ocr: Bool = false, permission: Bool = true) {
            self.application = application
            defaults.set(ocr, forKey: "screenOCREnabled")
            defaults.set(8, forKey: "ocrInterval")
            engine = AwarenessEngine(
                defaults: defaults, applicationProvider: { self.application }, permissionCheck: { permission },
                idleTimeProvider: { self.idle }, isLowPower: { self.lowPower },
                reader: { evidence, pid, done in
                    self.looks.append((evidence, pid))
                    if self.answers { done(self.screen) } else { self.pending = done }
                },
                now: { self.time }
            )
            engine.onSnapshot = { self.snapshots.append($0); self.durations.append($0.activeDuration) }
            engine.onSceneChange = { self.scenes.append($0) }
            engine.start()
            pump()
        }

        func answer() {
            pending?(screen)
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

    private static func workIsOneStretch() {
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

        // Nobody works an hour without looking at anything else.
        desk.work(minutes: 30)
        desk.application = wechat
        desk.work(minutes: 4)
        desk.application = terminal
        desk.work(minutes: 30)
        desk.application = safari
        desk.work(minutes: 4)
        desk.application = xcode
        desk.work(minutes: 8)
        expectEqual(desk.scenes.last, .jailWork, "A glance at a message must not end the stretch, nor must another work app")
        desk.application = safari
        desk.work(minutes: 6)
        desk.application = xcode
        desk.work(minutes: 1)
        expectEqual(desk.scenes.last, .coding, "Six minutes elsewhere are a break")

        desk.work(minutes: 60)
        desk.wait(8 * 3600)
        expectEqual(desk.durations.last, 0, "A night asleep must not count as work")
        desk.work(minutes: 10)
        desk.time -= 24 * 3600
        // The count starts again with the first look after the change.
        desk.work(minutes: 75.25)
        expectEqual(desk.scenes.last, .jailWork, "A clock set back must not stop the count")
        desk.engine.stop()
    }

    private static func resultsStayForAMoment() {
        let desk = Desk(xcode, ocr: true)
        desk.screen.text = "Build failed"
        desk.wait(9)
        expectEqual(desk.scenes.last, .debugging, "A failed build must be noticed")
        desk.screen.text = ""
        desk.wait(9)
        expectEqual(desk.scenes.last, .debugging, "The pet must not flicker between scenes")
        desk.wait(9)
        expectEqual(desk.scenes.last, .coding, "The alarm must end")
        desk.screen.text = "Build failed"
        desk.wait(9)
        desk.application = unknownApp
        desk.screen.text = ""
        desk.wait(1)
        expectEqual(desk.scenes.last, .companion, "Leaving the app must end the alarm at once")
        desk.engine.stop()
    }

    private static func onlyLooksWhereItHelps() {
        let desk = Desk(music, ocr: true)
        desk.work(minutes: 1)
        desk.application = word
        desk.work(minutes: 1)
        expect(desk.looks.isEmpty, "An app that says everything by its name must not be looked at")
        expectEqual(desk.snapshots.last?.sourceLabel, "前台 App", "Only the app was used")
        for (application, evidence) in [
            (xcode, WindowEvidence.text), (safari, .addressBar), (wechat, .title), (unknownApp, .title)
        ] {
            desk.application = application
            desk.wait(1)
            expectEqual(desk.looks.last?.evidence, evidence, "\(application.name): no more than needed")
            expectEqual(desk.looks.last?.pid, application.processIdentifier, "\(application.name): the frontmost app")
        }
        desk.engine.stop()

        // PRIVACY.md: a window is only read with the switch on and the permission given.
        for (ocr, permission) in [(false, true), (true, false)] {
            let closed = Desk(xcode, ocr: ocr, permission: permission)
            closed.work(minutes: 1)
            closed.engine.readNow()
            pump()
            expect(closed.looks.isEmpty, "OCR switch \(ocr), permission \(permission): no window may be read")
            closed.engine.stop()
        }
    }

    private static func keepsTheInterval() {
        let desk = Desk(xcode, ocr: true)
        desk.engine.setOCRInterval(30)
        pump()
        let first = desk.looks.count
        desk.wait(15)
        desk.wait(14)
        expectEqual(desk.looks.count, first, "The window must not be read before the interval is over")
        desk.wait(1)
        expectEqual(desk.looks.count, first + 1, "The window must be read after 30 seconds")
        desk.engine.readNow()
        pump()
        expectEqual(desk.looks.count, first + 2, "“立即识别一次” must not wait")
        desk.time -= 3600
        desk.wait(1)
        expectEqual(desk.looks.count, first + 3, "A clock set back must not stop recognition for an hour")
        desk.idle = 301
        desk.work(minutes: 5)
        expectEqual(desk.looks.count, first + 3, "Nobody is there, so nothing may be read")
        desk.idle = 1
        desk.wait(1)
        expectEqual(desk.looks.count, first + 4, "Back at the desk, the window must be read at once")

        // MANUAL.md: at least 30 seconds in Low Power Mode, however often apps change.
        desk.engine.setOCRInterval(8)
        pump()
        desk.lowPower = true
        desk.wait(31)
        let saving = desk.looks.count
        for index in 0..<10 {
            desk.application = index.isMultiple(of: 2) ? terminal : xcode
            desk.wait(2)
        }
        expectEqual(desk.looks.count, saving, "Switching apps must not break the promise of Low Power Mode")
        desk.wait(10)
        expectEqual(desk.looks.count, saving + 1, "Low Power Mode still reads every 30 seconds")
        desk.engine.stop()
    }

    private static func forgetsWhatItRead() {
        let desk = Desk(safari, ocr: true)
        desk.screen = WindowReading(title: "论文写作入门 - YouTube", text: "youtube.com")
        desk.wait(15)
        expectEqual(desk.scenes.last, .entertainment, "A video in the browser")
        expectEqual(desk.snapshots.last?.sourceLabel, "前台 App＋本地 OCR", "The source must be named")
        desk.idle = 20 * 60
        desk.wait(15)
        expectEqual(desk.scenes.last, .entertainment, "Watching needs no input")
        desk.idle = 31 * 60
        desk.wait(15)
        expectEqual(desk.scenes.last, .away, "Nobody watches for half an hour without moving")
        desk.wait(15)
        expect(desk.snapshots.last?.evidence == nil, "Nothing may be remembered while the person is away")
        desk.engine.stop()
    }

    private static func pausesAndPreviews() {
        let desk = Desk(xcode, ocr: true)
        desk.engine.pause(for: 1800)
        let (looks, snapshots) = (desk.looks.count, desk.snapshots.count)
        desk.application = safari
        desk.wait(1799)
        expect(desk.looks.count == looks && desk.snapshots.count == snapshots, "Nothing may be looked at during a pause")
        desk.wait(1)
        expect(!desk.engine.isPaused && desk.looks.count == looks + 1, "A pause must end by itself")

        desk.engine.preview(.meeting)
        let seen = desk.snapshots.count
        desk.wait(60)
        expect(desk.snapshots.count == seen && desk.scenes.last == .meeting, "A preview must not look at the app in front")
        desk.engine.stop()

        let reader = Desk(safari, ocr: true)
        reader.screen = WindowReading(title: "论文写作入门 - YouTube", text: "youtube.com")
        reader.wait(15)
        reader.answers = false
        reader.engine.pause(for: 0.1)
        reader.time += 0.1
        let before = reader.snapshots.count
        expectSoon({ reader.snapshots.count > before }, "A pause must end without anybody asking")
        expect(reader.snapshots.last?.evidence == nil, "A pause must forget what was read before")
        reader.engine.stop()
    }

    private static func lostCaptures() {
        let desk = Desk(xcode, ocr: true)
        desk.answers = false
        desk.wait(15)
        let lost = desk.looks.count
        desk.wait(15)
        desk.wait(15)
        expectEqual(desk.looks.count, lost, "Captures must not pile up")
        desk.answers = true
        desk.screen.text = "Build failed"
        desk.wait(31)
        expectEqual(desk.scenes.last, .debugging, "One capture that never reports back must not end recognition")
        desk.engine.stop()

        // The lost capture turns up after all.
        let late = Desk(xcode, ocr: true)
        late.answers = false
        late.wait(8)
        late.answers = true
        late.wait(61)
        let answered = late.looks.count
        late.answer()
        late.wait(8)
        expectEqual(late.looks.count, answered + 1, "One lost capture must not slow down the ones after it")
        late.engine.stop()

        let slow = Desk(xcode, ocr: true)
        slow.answers = false
        slow.wait(8)
        let looks = slow.looks.count
        slow.time += 3
        slow.answer()
        slow.wait(26)
        expectEqual(slow.looks.count, looks, "A reading that takes 3 seconds must not be repeated every 8")
        slow.wait(1)
        expectEqual(slow.looks.count, looks + 1, "A slow Mac still looks, only less often")
        slow.engine.stop()
    }

    private static func requestsAndResults() {
        let defaults = InMemoryDefaults()
        defaults.set(true, forKey: "screenOCREnabled")
        var application: ForegroundApp? = unknownApp
        var permission = true
        var reads = 0
        var captures = 0
        var completions: [(WindowReading) -> Void] = []
        var snapshots: [AwarenessSnapshot] = []
        var scenes: [PetScene] = []
        let engine = AwarenessEngine(
            defaults: defaults,
            applicationProvider: { reads += 1; return application },
            permissionCheck: { permission }, idleTimeProvider: { 1 }, isLowPower: { false },
            reader: { _, _, completion in captures += 1; completions.append(completion) }
        )
        engine.onSnapshot = { snapshots.append($0) }
        engine.onSceneChange = { scenes.append($0) }
        engine.start()
        expect(captures == 1 && snapshots.count == 1, "App classification must not wait for OCR")
        expect(snapshots.last!.evidence == nil, "No OCR source may be claimed before a result")

        application = nil
        engine.refreshNow()
        expect(snapshots.last!.appName == "桌面", "App changes must remain responsive during OCR")
        application = unknownApp
        engine.refreshNow()
        expect(captures == 1, "App switches must not queue extra captures")
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(captures == 2 && snapshots.last!.evidence == nil, "An old app's text must be rejected")
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.last!.evidence != nil && scenes.last == .research, "Current OCR must be delivered")

        engine.setOCRInterval(8)
        engine.pause(for: 600)
        let pausedCount = snapshots.count
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.count == pausedCount, "Pause must reject pending OCR")
        engine.resumeAutomatic()
        engine.preview(.meeting)
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(scenes.last == .meeting, "Pending OCR must not override manual preview")

        engine.resumeAutomatic()
        engine.setOCREnabled(false)
        let disabledOCRCount = snapshots.count
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.count == disabledOCRCount + 1 && snapshots.last!.evidence == nil, "Turning OCR off must drop the pending result")
        engine.setOCREnabled(true)
        engine.setEnabled(false)
        let disabledCount = snapshots.count
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.count == disabledCount, "Disabled awareness must reject pending OCR")

        engine.setEnabled(true)
        permission = false
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.last!.evidence == nil && !engine.hasScreenCapturePermission,
            "Revoking permission must clear cached OCR and its source label")
        permission = true
        engine.refreshNow()
        engine.setSuspended(true)
        let suspendedReads = reads
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        engine.refreshNow()
        expect(reads == suspendedReads, "A hidden/locked pet must not read the foreground app")
        engine.setSuspended(false)
        expect(!completions.isEmpty, "Wake must resume awareness")
        engine.stop()
        let stoppedReads = reads
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(reads == stoppedReads, "Stopped awareness must ignore callbacks")
        engine.start()
        expect(!completions.isEmpty, "The engine must restart after stop")
        completions.removeFirst()(WindowReading(title: "Google Scholar", text: "research paper"))
        pump()
        expect(snapshots.last!.evidence != nil, "OCR must work again after a restart")
        engine.stop()
    }

    private static func looksByItself() {
        func next(_ desk: Desk) -> TimeInterval { desk.engine.timer?.fireDate.timeIntervalSinceNow ?? 0 }
        let desk = Desk(music)
        expect((14...15).contains(next(desk)), "Without another app coming to the front, a look every 15 seconds")
        desk.lowPower = true
        desk.wait(1)
        expect((29...30).contains(next(desk)), "And every 30 seconds in Low Power Mode")

        // macOS says when another app comes to the front.
        let center = NSWorkspace.shared.notificationCenter
        func activate(_ application: ForegroundApp) {
            desk.application = application
            center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }
        let seen = desk.snapshots.count
        [xcode, safari, wechat].forEach(activate)
        expectSoon({ desk.snapshots.count > seen }, "A switch must be noticed at once")
        pump(0.2)
        expectEqual(desk.snapshots.count, seen + 1, "Going through apps quickly is one switch")
        expectEqual(desk.snapshots.last?.appName, "微信", "The app that stays in front counts")

        for (what, change) in [
            ("a pause", { desk.engine.pause(for: 600) }), ("a preview", { desk.engine.preview(.music) }),
            ("the switch off", { desk.engine.setEnabled(false) })
        ] as [(String, () -> Void)] {
            change()
            let before = desk.snapshots.count
            activate(xcode)
            pump(0.2)
            expectEqual(desk.snapshots.count, before, "No look during \(what)")
            desk.engine.setEnabled(true)
        }
        desk.engine.stop()
        expect(desk.engine.timer == nil, "Nothing may go on after the end")
        let last = desk.snapshots.count
        activate(safari)
        pump(0.2)
        expectEqual(desk.snapshots.count, last, "Nor may another app start it again")
    }

    /// Opening the control center must not make the pet watch itself.
    private static func overlooksItsOwnWindows() {
        let desk = Desk(xcode, ocr: true)
        let looks = desk.looks.count
        desk.application = app("肉鱼桌宠", "com.local.smile-desktop-pet", ProcessInfo.processInfo.processIdentifier)
        desk.wait(8)
        expectEqual(desk.snapshots.last?.appName, "Xcode", "The app behind the control center counts")
        expectEqual(desk.looks.count, looks + 1, "It is still looked at")
        expectEqual(desk.looks.last?.pid, xcode.processIdentifier, "And not the pet")
        desk.engine.stop()
    }

    private static func callsGoOnBehindTheSlides() {
        let desk = Desk(keynote)
        expect(!desk.engine.isInCall, "Slides alone are no call")
        desk.application = zoom
        desk.engine.refreshNow()
        expectEqual(desk.scenes.last, .meeting, "Zoom")
        desk.application = keynote
        desk.work(minutes: 29)
        expect(desk.engine.isInCall, "The call goes on while the slides are in front")
        desk.work(minutes: 2)
        expect(!desk.engine.isInCall, "Half an hour without its app ends the call")

        // Nobody touches the Mac during a long lecture.
        desk.application = zoom
        for _ in 0..<(3 * 240) {
            desk.idle += 15
            desk.time += 15
            desk.engine.refreshNow()
        }
        expectEqual(desk.scenes.last, .away, "Three hours without input")
        expect(desk.engine.isInCall, "Listening is part of the call")
        // Its app closed after the call, and nobody has come back yet.
        desk.application = keynote
        for minutes in [29, 31] {
            let end = desk.time + TimeInterval(minutes == 29 ? 29 * 60 : 2 * 60)
            while desk.time < end {
                desk.idle += 15
                desk.time += 15
                desk.engine.refreshNow()
            }
            expectEqual(desk.engine.isInCall, minutes == 29, "In a call \(minutes) minutes after its app was in front")
        }
        desk.idle = 1
        desk.application = zoom
        desk.engine.refreshNow()
        expect(desk.engine.isInCall, "The next call")
        // A call in a browser is only known from its address, which nobody reads then.
        let meet = Desk(safari, ocr: true)
        meet.screen = WindowReading(title: "Meet", text: "meet.google.com/abc-defg-hij")
        meet.wait(8)
        expect(meet.engine.isInCall, "A call in a browser")
        for (application, minutes) in [(safari, 60), (keynote, 1), (safari, 31)] as [(ForegroundApp, Int)] {
            meet.application = application
            for _ in 0..<(4 * minutes) {
                meet.idle += 15
                meet.time += 15
                meet.engine.refreshNow()
            }
        }
        expect(meet.engine.isInCall, "Another app came to the front for a minute, while nobody was there")
        meet.engine.stop()
        desk.engine.setEnabled(false)
        expect(!desk.engine.isInCall, "Without awareness, the pet knows of no call")
        desk.engine.stop()
    }
}
