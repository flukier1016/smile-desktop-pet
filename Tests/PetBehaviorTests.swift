import AppKit

/// What the pet says, when it keeps quiet, and that every switch does its job.
enum PetBehaviorTests {
    static func run(sprite: NSImage) {
        messagesTakeTurns(sprite)
        aFinishedDayIsNeverMissed(sprite)
        callsStayQuiet(sprite)
        quietModeIsQuiet(sprite)
        voiceOverHearsTheAnswers(sprite)
        mouseAndWheel(sprite)
        controlCenterDoesWhatItSays(sprite)
        firstLaunchSaysHello(sprite)
        oldTimersAreGone(sprite)
        screensAndSleep(sprite)
        travelStartsANewDay(sprite)
    }

    private static func messagesTakeTurns(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        func say(_ kind: PetMessage.Kind, _ text: String) { view.showMessage(text, duration: 5, kind: kind) }
        let cases: [(said: [(PetMessage.Kind, String)], shown: [String])] = [
            ([(.answer, "a"), (.chatter, "b")], ["a", "b"]),
            ([(.answer, "a"), (.chatter, "b"), (.chatter, "c")], ["a", "c"]),
            ([(.answer, "a"), (.chatter, "b"), (.answer, "c")], ["c"]),
            ([(.chatter, "a"), (.chatter, "b")], ["b"]),
            ([(.chatter, "a"), (.answer, "b")], ["b"]),
            ([(.news, "a"), (.answer, "b")], ["b", "a"]),
            ([(.news, "a"), (.chatter, "b"), (.answer, "c")], ["c", "a"]),
            ([(.answer, "a"), (.answer, "b")], ["b"])
        ]
        for (said, shown) in cases {
            view.showMessages([])
            said.forEach(say)
            expectEqual(host.remainingLines(), shown, "After \(said)")
        }
        for (seconds, shown) in [(1.5, ["b", "a"]), (2.5, ["b"])] {
            say(.news, "a")
            view.messageTimer?.fireDate = Date(timeIntervalSinceNow: 5 - seconds)
            say(.answer, "b")
            expectEqual(host.remainingLines(), shown, "News that was shown for \(seconds) seconds")
        }
        view.showMessage("a", duration: 0.05)
        view.showMessage("b", duration: 5)
        pump(0.15)
        expectEqual(view.message, "b", "The timer of an old line must not end the next one")
        host.controller.stop()
    }

    private static func aFinishedDayIsNeverMissed(_ sprite: NSImage) {
        let cares: [(PetController) -> Void] = [{ $0.pat() }, { $0.feed() }, { $0.praise() }, { $0.fortune() }]
        let interruptions: [(name: String, action: (PetHost) -> Void)] = [
            ("a walk", { $0.controller.takeAWalk() }), ("a pat", { $0.controller.pat() }),
            ("another app", { $0.open(.mail) }), ("a new size", { $0.choose(Tag.large) })
        ]
        for last in cares.indices {
            for interruption in interruptions {
                let host = PetHost(sprite: sprite)
                for index in cares.indices where index != last { cares[index](host.controller) }
                cares[last](host.controller)
                interruption.action(host)
                let lines = host.remainingLines()
                for news in ["今日照顾全部完成！连续 1 天 🔥", "升级啦！Lv.2 · 熟悉同桌 ✨"] {
                    expectEqual(lines.filter { $0 == news }.count, 1, "“\(news)” after \(interruption.name), in \(lines)")
                }
                host.controller.stop()
            }
        }
    }

    /// MANUAL.md promises one greeting and then silence, for a screen that is shared.
    private static func callsStayQuiet(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        func chatter() -> String? {
            for _ in 0..<20 where view.message == nil { host.controller.idleMoment() }
            return view.message
        }
        view.showMessages([])
        host.open(.zoom)
        expect(PetScene.meeting.arrivalPhrases.contains(view.message ?? ""), "The pet greets a call once")
        for app in [ForegroundApp.zoom, .keynote, .mail, .zoom, .keynote] {
            view.showMessages([])
            host.open(app, after: 500)
            expectEqual(chatter(), nil, "\(app.name) during a call")
        }
        host.controller.pat()
        expect(view.message != nil, "The pet still answers")
        view.showMessages([])
        host.open(.keynote, after: 1801)
        expect(PetScene.presentation.idlePhrases.contains(chatter() ?? ""), "The pet chats again half an hour later")
        view.showMessages([])
        host.open(.zoom)
        expect(PetScene.meeting.arrivalPhrases.contains(view.message ?? ""), "The next call is greeted again")

        host.preview(.debugging)
        expect(PetScene.debugging.arrivalPhrases.contains(view.message ?? ""), "A preview shows everything, even in a call")
        host.controller.stop()

        let previewing = PetHost(sprite: sprite)
        previewing.preview(.meeting)
        previewing.controller.petView.showMessages([])
        previewing.controller.idleMoment()
        expectEqual(previewing.controller.petView.message, nil, "“开会静音” is silent in a preview as well")
        previewing.preview(.coding)
        previewing.controller.petView.showMessages([])
        previewing.controller.idleMoment()
        expect(PetScene.coding.idlePhrases.contains(previewing.controller.petView.message ?? ""), "A preview is no call")
        previewing.controller.stop()
    }

    private static func quietModeIsQuiet(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        host.choose(Tag.quiet)
        expect(view.isQuiet, "Quiet mode must stop the motion as well")
        view.showMessages([])
        host.open(.mail)
        expectEqual(host.controller.currentScene, .email, "The scene still follows the app")
        expectEqual(view.message, nil, "A new scene must not talk in quiet mode")
        host.choose(Tag.quiet)
        expect(!view.isQuiet, "The motion must come back after quiet mode")
        host.controller.stop()
    }

    private static func voiceOverHearsTheAnswers(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        host.announced = []
        host.controller.fortune()
        expect(host.announced.count == 1 && host.announced[0].hasPrefix(CompanionDailyContent.fortune()), "The fortune must be read out")
        view.showMessages([])
        host.controller.idleMoment()
        host.open(.mail)
        expectEqual(host.announced.count, 1, "Small talk must not interrupt the screen reader")

        let before = host.experience
        expect(view.accessibilityPerformPress() && host.experience > before, "Pressing the pet with VoiceOver must pat it")
        host.choose(Tag.quiet)
        let (experience, sounds) = (host.experience, host.sounds)
        _ = view.accessibilityPerformPress()
        expect(host.experience == experience && host.sounds == sounds, "Quiet mode applies to VoiceOver as well")
        expectEqual(host.announced.last, "嘘…我在安静模式里打盹 😴", "The pet must say why")
        host.controller.stop()
    }

    private static func mouseAndWheel(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        for (type, act) in [(NSEvent.EventType.leftMouseDown, view.mouseDown), (.leftMouseUp, view.mouseUp)] {
            act(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 100, y: 60), modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )!)
        }
        expect(host.experience > 0 && host.sounds == ["Pop"], "A click must be answered")

        for (flags, changes) in [(CGEventFlags.maskAlternate, true), ([], false)] {
            let width = host.controller.panel.frame.width
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0)!
            wheel.flags = flags
            view.scrollWheel(with: NSEvent(cgEvent: wheel)!)
            expectEqual(host.controller.panel.frame.width != width, changes, "Only Option and the wheel change the size")
        }
        host.controller.stop()
    }

    private static func controlCenterDoesWhatItSays(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose { $0.title.hasPrefix("✨ 打开控制中心") }
        guard let root = host.presented.last?.contentView else { return expect(false, "The control center must open") }
        func button(_ title: String) -> NSButton { ControlCenterTests.find(NSButton.self, in: root) { $0.title.hasSuffix(title) }! }
        func segments(_ first: String) -> NSSegmentedControl {
            ControlCenterTests.find(NSSegmentedControl.self, in: root) { $0.label(forSegment: 0) == first }!
        }
        func select(_ index: Int, of control: NSSegmentedControl) {
            control.selectedSegment = index
            control.sendAction(control.action, to: control.target)
        }
        /// The boxes that the companion page ticks.
        func ticks() -> String? { ControlCenterTests.find(NSTextField.self, in: root) { $0.stringValue.contains("○ 抽签") }?.stringValue }

        for (title, cares, ticked) in [
            ("喂食", ["feed"], "○ 摸摸   ✓ 喂食   ○ 夸夸   ○ 抽签"), ("摸摸", ["feed", "pat"], "✓ 摸摸   ✓ 喂食   ○ 夸夸   ○ 抽签"),
            ("夸夸", ["feed", "pat", "praise"], "✓ 摸摸   ✓ 喂食   ✓ 夸夸   ○ 抽签"), ("今日签", ["feed", "fortune", "pat", "praise"], nil)
        ] {
            button(title).performClick(nil)
            expectEqual(host.defaults.stringArray(forKey: "companion.dailyCare"), cares, "“\(title)” must do what it says")
            expectEqual(ticks(), ticked, "The open control center must show it")
        }
        let experience = host.experience
        button("散步").performClick(nil)
        expect(host.controller.petView.walking && host.experience > experience, "“散步” must start a walk")
        button("庆祝").performClick(nil)
        expectEqual(host.sounds.last, "Glass", "“庆祝” must celebrate")

        let awareness = button("自动感知场景")
        expect(awareness.isHiddenOrHasHiddenAncestor, "The companion page comes first")
        select(1, of: segments("♥︎ 陪伴"))
        expect(!awareness.isHiddenOrHasHiddenAncestor, "“设置” must open the settings")
        host.choose { $0.title.hasPrefix("✨ 打开控制中心") }
        expect(!awareness.isHiddenOrHasHiddenAncestor, "The control center remembers its page")
        host.choose(Tag.companion)
        expect(awareness.isHiddenOrHasHiddenAncestor, "MANUAL.md: the item with the level leads to the companion page")
        expectEqual(host.presented.count, 3, "Each item must bring the window to the front")

        let speeds = segments("灵敏 8s")
        expect(!speeds.isEnabled, "Without OCR there is no interval to choose")
        host.permission = true
        host.choose(Tag.ocr)
        expect(speeds.isEnabled, "The open control center must follow the menu")
        for (index, seconds) in [8.0, 15, 30].enumerated() {
            select(index, of: speeds)
            expectEqual(host.controller.awarenessEngine.ocrInterval, seconds, "Segment \(index)")
            expectEqual((0..<3).map { host.isOn(Tag.fastOCR + $0) }, (0..<3).map { $0 == index }, "The menu must agree")
        }
        host.controller.stop()
    }

    private static func firstLaunchSaysHello(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite) { $0.defaults.removeObject(forKey: "didShowCompanionWelcomeV140") }
        expectEqual(host.scheduled.map(\.delay), [0.9], "The control center waits for the pet to appear")
        host.scheduled.last?.work.perform()
        expectEqual(host.presented.count, 1, "The first launch must show the control center")
        expectEqual(host.controller.petView.message, "以后每天来摸摸、喂食、夸夸、抽签，我会慢慢长大～", "And explain the daily care")
        host.controller.stop()
        let again = PetHost(sprite: sprite) { $0.defaults.set(host.defaults.bool(forKey: "didShowCompanionWelcomeV140"), forKey: "didShowCompanionWelcomeV140") }
        expectEqual(again.scheduled.count, 0, "Once is enough")
        again.controller.stop()
    }

    private static func oldTimersAreGone(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.controller.hideForFiveMinutes()
        host.controller.bringBack()
        expect(host.scheduled.last!.work.isCancelled, "Called back, the pet must not return a second time")
        host.controller.hideForFiveMinutes()
        host.controller.hideForFiveMinutes()
        expect(host.scheduled[host.scheduled.count - 2].work.isCancelled, "Five more minutes must be five minutes")
        host.controller.saySomething()
        expect(host.visible, "Whoever speaks must be seen")

        host.choose(Tag.quiet)
        host.choose(Tag.quiet)
        expect(host.scheduled.last!.work.isCancelled, "The timer of an old quiet mode must not end the next one")
        host.controller.idleTimer?.fire()
        expect(host.controller.idleTimer?.isValid == true, "Small talk must go on")
        expect(host.controller.statusMenu.delegate === host.controller, "The menu must ask for its state before it opens")
        host.controller.stop()
    }

    private static func screensAndSleep(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        func isOnAScreen() -> Bool { NSScreen.screens.contains { $0.visibleFrame.contains(host.controller.panel.frame) } }
        host.controller.panel.setFrameOrigin(NSPoint(x: 90_000, y: 90_000))
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        expect(isOnAScreen(), "A display that is gone must not take the pet along")
        host.choose(Tag.mini)
        host.controller.panel.setFrameOrigin((NSScreen.main ?? NSScreen.screens[0]).visibleFrame.origin)
        host.choose(Tag.large)
        expect(isOnAScreen(), "A larger pet must stay on the screen")

        for (name, active) in [(NSWorkspace.willSleepNotification, false), (NSWorkspace.didWakeNotification, true)] {
            NSWorkspace.shared.notificationCenter.post(name: name, object: nil)
            pump(0.01)
            expectEqual(host.controller.petView.isActive, active, name.rawValue)
        }
        host.controller.stop()
    }

    private static func travelStartsANewDay(_ sprite: NSImage) {
        let home = ProcessInfo.processInfo.environment["TZ"]
        func travel(to zone: String?) {
            if let zone { setenv("TZ", zone, 1) } else { unsetenv("TZ") }
            NSTimeZone.resetSystemTimeZone()
        }
        // It is never the same day in these two places.
        travel(to: "Pacific/Pago_Pago")
        let host = PetHost(sprite: sprite)
        host.controller.feed()
        expect(host.title(Tag.companion).hasSuffix("1/4"), "Feeding must show in the menu")
        travel(to: "Pacific/Kiritimati")
        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
        pump()
        expect(host.title(Tag.companion).hasSuffix("0/4"), "A new date must reach the menu, not \(host.title(Tag.companion))")
        host.controller.stop()
        travel(to: home)
    }
}
